//
//  LCSHTTPS.c
//  lichess-client-legacy
//

#include "LCSHTTPS.h"
#include "bearssl/bearssl.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <errno.h>
#include <unistd.h>
#include <pthread.h>
#include <sys/types.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <netdb.h>

static void seterr(char *err, size_t n, const char *fmt, ...) __attribute__((format(printf, 3, 4)));
#include <stdarg.h>
static void seterr(char *err, size_t n, const char *fmt, ...) {
    if (!err || n == 0) return;
    va_list ap; va_start(ap, fmt); vsnprintf(err, n, fmt, ap); va_end(ap);
}

/* ------------------------------------------------------------------ */
/* Trust anchors                                                       */
/* ------------------------------------------------------------------ */

typedef struct { unsigned char *buf; size_t len, cap; } bvec;

static int bvec_add(bvec *v, const void *data, size_t n) {
    if (v->len + n > v->cap) {
        size_t nc = v->cap ? v->cap * 2 : 256;
        while (nc < v->len + n) nc *= 2;
        unsigned char *nb = (unsigned char *)realloc(v->buf, nc);
        if (!nb) return -1;
        v->buf = nb; v->cap = nc;
    }
    if (n) memcpy(v->buf + v->len, data, n);
    v->len += n;
    return 0;
}

static void bytes_append(void *ctx, const void *data, size_t len) { bvec_add((bvec *)ctx, data, len); }

static pthread_mutex_t g_ta_lock = PTHREAD_MUTEX_INITIALIZER;
static br_x509_trust_anchor *g_ta = NULL;
static size_t g_ta_len = 0, g_ta_cap = 0;

static unsigned char *dupbytes(const unsigned char *p, size_t n) {
    unsigned char *r = (unsigned char *)malloc(n ? n : 1);
    if (r && n) memcpy(r, p, n);
    return r;
}

// Converts one DER certificate into a trust anchor. Returns 0 on success, 1 if skipped, -1 on error.
static int add_anchor(br_x509_trust_anchor **list, size_t *len, size_t *cap, const unsigned char *der, size_t der_len) {
    br_x509_decoder_context dc;
    bvec dn = { NULL, 0, 0 };
    br_x509_decoder_init(&dc, bytes_append, &dn);
    br_x509_decoder_push(&dc, der, der_len);
    br_x509_pkey *pk = br_x509_decoder_get_pkey(&dc);
    if (pk == NULL || !br_x509_decoder_isCA(&dc)) { free(dn.buf); return 1; }

    if (*len == *cap) {
        size_t nc = *cap ? *cap * 2 : 64;
        br_x509_trust_anchor *nl = (br_x509_trust_anchor *)realloc(*list, nc * sizeof **list);
        if (!nl) { free(dn.buf); return -1; }
        *list = nl; *cap = nc;
    }
    br_x509_trust_anchor *ta = &(*list)[*len];
    memset(ta, 0, sizeof *ta);
    ta->dn.data = dn.buf;
    ta->dn.len = dn.len;
    ta->flags = BR_X509_TA_CA;
    switch (pk->key_type) {
    case BR_KEYTYPE_RSA:
        ta->pkey.key_type = BR_KEYTYPE_RSA;
        ta->pkey.key.rsa.n = dupbytes(pk->key.rsa.n, pk->key.rsa.nlen);
        ta->pkey.key.rsa.nlen = pk->key.rsa.nlen;
        ta->pkey.key.rsa.e = dupbytes(pk->key.rsa.e, pk->key.rsa.elen);
        ta->pkey.key.rsa.elen = pk->key.rsa.elen;
        break;
    case BR_KEYTYPE_EC:
        ta->pkey.key_type = BR_KEYTYPE_EC;
        ta->pkey.key.ec.curve = pk->key.ec.curve;
        ta->pkey.key.ec.q = dupbytes(pk->key.ec.q, pk->key.ec.qlen);
        ta->pkey.key.ec.qlen = pk->key.ec.qlen;
        break;
    default:
        free(dn.buf);
        return 1;
    }
    (*len)++;
    return 0;
}

int lcs_https_root_count(void) {
    pthread_mutex_lock(&g_ta_lock);
    int n = (int)g_ta_len;
    pthread_mutex_unlock(&g_ta_lock);
    return n;
}

int lcs_https_load_roots(const char *pem_path, char *err, size_t errlen) {
    pthread_mutex_lock(&g_ta_lock);
    if (g_ta_len > 0) { int n = (int)g_ta_len; pthread_mutex_unlock(&g_ta_lock); return n; }

    FILE *f = pem_path ? fopen(pem_path, "rb") : NULL;
    if (!f) {
        seterr(err, errlen, "cannot open CA bundle %s", pem_path ? pem_path : "(null)");
        pthread_mutex_unlock(&g_ta_lock);
        return -1;
    }
    br_x509_trust_anchor *list = NULL; size_t len = 0, cap = 0;
    br_pem_decoder_context pc;
    br_pem_decoder_init(&pc);
    bvec der = { NULL, 0, 0 };
    int in_cert = 0, failed = 0;
    unsigned char chunk[4096];
    size_t got;
    while (!failed && (got = fread(chunk, 1, sizeof chunk, f)) > 0) {
        size_t off = 0;
        while (off < got && !failed) {
            off += br_pem_decoder_push(&pc, chunk + off, got - off);
            switch (br_pem_decoder_event(&pc)) {
            case BR_PEM_BEGIN_OBJ: {
                const char *name = br_pem_decoder_name(&pc);
                in_cert = (strcmp(name, "CERTIFICATE") == 0 || strcmp(name, "X509 CERTIFICATE") == 0);
                der.len = 0;
                if (in_cert) br_pem_decoder_setdest(&pc, bytes_append, &der);
                else br_pem_decoder_setdest(&pc, NULL, NULL);
                break;
            }
            case BR_PEM_END_OBJ:
                if (in_cert) {
                    if (add_anchor(&list, &len, &cap, der.buf, der.len) < 0) failed = 1;
                    in_cert = 0;
                }
                break;
            case BR_PEM_ERROR:
                failed = 1;
                break;
            default:
                break;
            }
        }
    }
    fclose(f);
    free(der.buf);
    if (failed || len == 0) {
        seterr(err, errlen, "failed to parse CA bundle (%zu roots)", len);
        free(list);
        pthread_mutex_unlock(&g_ta_lock);
        return -1;
    }
    g_ta = list; g_ta_len = len; g_ta_cap = cap;
    pthread_mutex_unlock(&g_ta_lock);
    return (int)len;
}

/* ------------------------------------------------------------------ */
/* Socket I/O callbacks for BearSSL                                    */
/* ------------------------------------------------------------------ */

typedef struct { int fd; lcs_https_request *req; } sockctx;

static int sock_read(void *ctx, unsigned char *buf, size_t len) {
    sockctx *s = (sockctx *)ctx;
    for (;;) {
        if (s->req->cancel) return -1;
        ssize_t n = recv(s->fd, buf, len, 0);
        if (n < 0) {
            if (errno == EINTR) continue;
#ifdef LCS_HTTPS_DEBUG
            fprintf(stderr, "[https] recv errno=%d\n", errno);
#endif
            return -1;
        }
        if (n == 0) {
#ifdef LCS_HTTPS_DEBUG
            fprintf(stderr, "[https] peer closed connection\n");
#endif
            return -1;       // peer closed without TLS close_notify
        }
        return (int)n;
    }
}

static int sock_write(void *ctx, const unsigned char *buf, size_t len) {
    sockctx *s = (sockctx *)ctx;
    for (;;) {
        if (s->req->cancel) return -1;
        ssize_t n = send(s->fd, buf, len, 0);
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        return (int)n;
    }
}

static int tcp_connect(const char *host, int port, int timeout_s, char *err, size_t errlen) {
    struct addrinfo hints, *res = NULL, *ai;
    char portstr[16];
    memset(&hints, 0, sizeof hints);
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    snprintf(portstr, sizeof portstr, "%d", port);
    int gai = getaddrinfo(host, portstr, &hints, &res);
    if (gai != 0) { seterr(err, errlen, "DNS lookup failed for %s: %s", host, gai_strerror(gai)); return -1; }
    int fd = -1;
    for (ai = res; ai; ai = ai->ai_next) {
        fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
        if (fd < 0) continue;
        struct timeval tv; tv.tv_sec = timeout_s > 0 ? timeout_s : 60; tv.tv_usec = 0;
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof tv);
#ifdef SO_NOSIGPIPE
        { int one = 1; setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one); }
#endif
        { int one = 1; setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one); }
        if (connect(fd, ai->ai_addr, ai->ai_addrlen) == 0) break;
        close(fd); fd = -1;
    }
    freeaddrinfo(res);
    if (fd < 0) seterr(err, errlen, "could not connect to %s:%d (%s)", host, port, strerror(errno));
    return fd;
}

/* ------------------------------------------------------------------ */
/* Buffered reader over the TLS stream                                 */
/* ------------------------------------------------------------------ */

typedef struct {
    br_sslio_context *ioc;
    unsigned char buf[4096];
    size_t pos, len;
    int eof;           // clean end of stream
    int error;         // transport / TLS error
} reader;

// Ensures at least one byte is buffered. Returns 1 if data available, 0 on EOF/error.
static int rd_fill(reader *r) {
    if (r->pos < r->len) return 1;
    if (r->eof || r->error) return 0;
    int n = br_sslio_read(r->ioc, r->buf, sizeof r->buf);
    if (n <= 0) {
        r->error = 1;
        return 0;
    }
    r->pos = 0; r->len = (size_t)n;
    return 1;
}

static int rd_byte(reader *r) {
    if (!rd_fill(r)) return -1;
    return r->buf[r->pos++];
}

// Reads up to max bytes, returning as soon as some are available.
static size_t rd_some(reader *r, unsigned char *out, size_t max) {
    if (!rd_fill(r)) return 0;
    size_t n = r->len - r->pos;
    if (n > max) n = max;
    memcpy(out, r->buf + r->pos, n);
    r->pos += n;
    return n;
}

// Reads a line terminated by LF (CR stripped). Returns length, or -1 on EOF/error/overflow.
static int rd_line(reader *r, char *out, size_t max) {
    size_t n = 0;
    for (;;) {
        int c = rd_byte(r);
        if (c < 0) return -1;
        if (c == '\n') break;
        if (c == '\r') continue;
        if (n + 1 >= max) return -1;
        out[n++] = (char)c;
    }
    out[n] = 0;
    return (int)n;
}

/* ------------------------------------------------------------------ */
/* HTTP                                                                */
/* ------------------------------------------------------------------ */

static int ci_prefix(const char *line, const char *name) {
    size_t n = strlen(name);
    for (size_t i = 0; i < n; i++) {
        if (tolower((unsigned char)line[i]) != tolower((unsigned char)name[i])) return 0;
    }
    return line[n] == ':';
}

static int skip_header(const char *line) {
    return ci_prefix(line, "Host") || ci_prefix(line, "Connection") || ci_prefix(line, "Content-Length") ||
           ci_prefix(line, "Accept-Encoding") || ci_prefix(line, "Transfer-Encoding") || ci_prefix(line, "Keep-Alive");
}

static int tls_write_all(br_sslio_context *ioc, const void *data, size_t len) {
    return br_sslio_write_all(ioc, data, len);
}

int lcs_https_perform(lcs_https_request *req, const lcs_https_handler *h, char *err, size_t errlen) {
    int rc = LCS_HTTPS_IO;
    int fd = -1;
    unsigned char *iobuf = NULL;
    br_ssl_client_context *sc = NULL;
    br_x509_minimal_context *xc = NULL;
    br_sslio_context ioc;
    reader *rdr = NULL;
    char *hdrblock = NULL;
    size_t hdrcap = 0, hdrlen = 0;

    req->fd = -1;
    if (err && errlen) err[0] = 0;

    pthread_mutex_lock(&g_ta_lock);
    br_x509_trust_anchor *ta = g_ta; size_t ta_len = g_ta_len;
    pthread_mutex_unlock(&g_ta_lock);
    if (ta_len == 0) { seterr(err, errlen, "no trusted root certificates loaded"); return LCS_HTTPS_TLS; }

    fd = tcp_connect(req->host, req->port, req->idle_timeout_s, err, errlen);
    if (fd < 0) return LCS_HTTPS_CONNECT;
    req->fd = fd;
    if (req->cancel) { rc = LCS_HTTPS_CANCELLED; goto done; }

    sc = (br_ssl_client_context *)malloc(sizeof *sc);
    xc = (br_x509_minimal_context *)malloc(sizeof *xc);
    iobuf = (unsigned char *)malloc(BR_SSL_BUFSIZE_BIDI);
    rdr = (reader *)calloc(1, sizeof *rdr);
    if (!sc || !xc || !iobuf || !rdr) { seterr(err, errlen, "out of memory"); goto done; }

    br_ssl_client_init_full(sc, xc, ta, ta_len);
    br_ssl_engine_set_buffer(&sc->eng, iobuf, BR_SSL_BUFSIZE_BIDI, 1);
    if (!br_ssl_client_reset(sc, req->host, 0)) {
        seterr(err, errlen, "TLS reset failed");
        rc = LCS_HTTPS_TLS; goto done;
    }
    sockctx sctx; sctx.fd = fd; sctx.req = req;
    br_sslio_init(&ioc, &sc->eng, sock_read, &sctx, sock_write, &sctx);

    /* ---- build and send the request ---- */
    {
        size_t cap = 1024 + strlen(req->path) + strlen(req->host);
        for (const char *const *hp = req->headers; hp && *hp; hp++) cap += strlen(*hp) + 2;
        char *head = (char *)malloc(cap);
        if (!head) { seterr(err, errlen, "out of memory"); goto done; }
        int n = snprintf(head, cap, "%s %s HTTP/1.1\r\nHost: %s\r\nConnection: close\r\nAccept-Encoding: identity\r\n",
                         req->method, req->path, req->host);
        for (const char *const *hp = req->headers; hp && *hp; hp++) {
            if (skip_header(*hp)) continue;
            n += snprintf(head + n, cap - n, "%s\r\n", *hp);
        }
        if (req->body_len > 0 || strcmp(req->method, "POST") == 0 || strcmp(req->method, "PUT") == 0) {
            n += snprintf(head + n, cap - n, "Content-Length: %zu\r\n", req->body_len);
        }
        n += snprintf(head + n, cap - n, "\r\n");
        int ok = tls_write_all(&ioc, head, (size_t)n) == 0;
        free(head);
        if (ok && req->body_len > 0) ok = tls_write_all(&ioc, req->body, req->body_len) == 0;
        if (ok) ok = br_sslio_flush(&ioc) == 0;
        if (!ok) {
            int e = br_ssl_engine_last_error(&sc->eng);
            if (req->cancel) { rc = LCS_HTTPS_CANCELLED; goto done; }
            seterr(err, errlen, "TLS handshake/send failed (BearSSL error %d)", e);
            rc = (e != 0 && e != BR_ERR_IO) ? LCS_HTTPS_TLS : LCS_HTTPS_IO;
            goto done;
        }
    }

    /* ---- read status line + headers ---- */
    rdr->ioc = &ioc;
    {
        char line[8192];
        int status = 0;
        for (;;) {      // loop to skip 1xx responses
            int ll = rd_line(rdr, line, sizeof line);
            if (ll < 0) {
                if (req->cancel) { rc = LCS_HTTPS_CANCELLED; goto done; }
                seterr(err, errlen, "connection closed before response (BearSSL error %d)",
                       br_ssl_engine_last_error(&sc->eng));
                goto done;
            }
            if (strncmp(line, "HTTP/", 5) != 0 || (status = atoi(strchr(line, ' ') ? strchr(line, ' ') + 1 : "0")) == 0) {
                seterr(err, errlen, "bad HTTP status line");
                goto done;
            }
            hdrlen = 0;
            long content_length = -1; int chunked = 0;
            for (;;) {
                ll = rd_line(rdr, line, sizeof line);
                if (ll < 0) { seterr(err, errlen, "truncated HTTP headers"); goto done; }
                if (ll == 0) break;
                if (hdrlen + (size_t)ll + 3 > hdrcap) {
                    hdrcap = hdrcap ? hdrcap * 2 : 2048;
                    while (hdrcap < hdrlen + (size_t)ll + 3) hdrcap *= 2;
                    char *nb = (char *)realloc(hdrblock, hdrcap);
                    if (!nb) { seterr(err, errlen, "out of memory"); goto done; }
                    hdrblock = nb;
                }
                memcpy(hdrblock + hdrlen, line, (size_t)ll);
                hdrlen += (size_t)ll;
                hdrblock[hdrlen++] = '\r'; hdrblock[hdrlen++] = '\n';
                if (ci_prefix(line, "Content-Length")) content_length = atol(strchr(line, ':') + 1);
                else if (ci_prefix(line, "Transfer-Encoding") && strstr(line, "chunked")) chunked = 1;
            }
            if (status >= 100 && status < 200) continue;      // informational, read the next one

            if (h->on_headers && h->on_headers(h->ctx, status, hdrblock ? hdrblock : "", hdrlen) != 0) {
                rc = LCS_HTTPS_CANCELLED; goto done;
            }

            int no_body = (strcmp(req->method, "HEAD") == 0 || status == 204 || status == 304);
            unsigned char data[4096];
            if (no_body) { rc = LCS_HTTPS_OK; goto done; }

            if (chunked) {
                for (;;) {
                    ll = rd_line(rdr, line, sizeof line);
                    if (ll < 0) goto body_error;
                    if (ll == 0) continue;                       // tolerate blank line between chunks
                    unsigned long size = strtoul(line, NULL, 16);
                    if (size == 0) {
                        while ((ll = rd_line(rdr, line, sizeof line)) > 0) { }   // trailers
                        rc = LCS_HTTPS_OK; goto done;
                    }
                    while (size > 0) {
                        size_t want = size < sizeof data ? (size_t)size : sizeof data;
                        size_t got = rd_some(rdr, data, want);
                        if (got == 0) goto body_error;
                        size -= got;
                        if (h->on_data && h->on_data(h->ctx, data, got) != 0) { rc = LCS_HTTPS_CANCELLED; goto done; }
                    }
                }
            } else if (content_length >= 0) {
                long remaining = content_length;
                while (remaining > 0) {
                    size_t want = remaining < (long)sizeof data ? (size_t)remaining : sizeof data;
                    size_t got = rd_some(rdr, data, want);
                    if (got == 0) goto body_error;
                    remaining -= (long)got;
                    if (h->on_data && h->on_data(h->ctx, data, got) != 0) { rc = LCS_HTTPS_CANCELLED; goto done; }
                }
                rc = LCS_HTTPS_OK; goto done;
            } else {
                size_t got;
                while ((got = rd_some(rdr, data, sizeof data)) > 0) {
                    if (h->on_data && h->on_data(h->ctx, data, got) != 0) { rc = LCS_HTTPS_CANCELLED; goto done; }
                }
                // Close-delimited body: end of stream is the normal terminator.
                rc = LCS_HTTPS_OK; goto done;
            }
        body_error:
            if (req->cancel) { rc = LCS_HTTPS_CANCELLED; goto done; }
            seterr(err, errlen, "connection lost while reading body (BearSSL error %d)",
                   br_ssl_engine_last_error(&sc->eng));
            rc = LCS_HTTPS_IO;
            goto done;
        }
    }

done:
    if (sc && rc == LCS_HTTPS_OK) br_sslio_close(&ioc);
    if (rc != LCS_HTTPS_OK && rc != LCS_HTTPS_CANCELLED && sc && err && errlen && err[0] == 0) {
        seterr(err, errlen, "failed (BearSSL error %d)", br_ssl_engine_last_error(&sc->eng));
    }
    req->fd = -1;
    if (fd >= 0) close(fd);
    free(hdrblock);
    free(rdr);
    free(iobuf);
    free(xc);
    free(sc);
    return rc;
}
