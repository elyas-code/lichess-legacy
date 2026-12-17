// Host-side test of LCSHTTPS (BearSSL TLS 1.2 client) against the real lichess.org.
// Usage: tests/run-https.sh   (set LICHESS_TOKEN to also test authenticated calls; never printed)
#include "../lichess-client-legacy/LCSHTTPS.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <signal.h>

typedef struct { int status; char headers[8192]; char body[65536]; size_t blen; int limit; } cap_t;

static int on_h(void *c, int status, const char *h, size_t n) {
    cap_t *p = c; p->status = status; if (n >= sizeof p->headers) n = sizeof p->headers - 1;
    memcpy(p->headers, h, n); p->headers[n] = 0; return 0;
}
static int on_d(void *c, const unsigned char *d, size_t n) {
    cap_t *p = c; size_t room = sizeof p->body - 1 - p->blen; if (n > room) n = room;
    memcpy(p->body + p->blen, d, n); p->blen += n; p->body[p->blen] = 0;
    return (p->limit && (int)p->blen >= p->limit) ? 1 : 0;
}

static int run(const char *method, const char *host, const char *path, const char *const *hdrs, const char *body, cap_t *cap, char *err) {
    memset(cap, 0, sizeof *cap);
    lcs_https_request r; memset(&r, 0, sizeof r);
    r.method = method; r.host = host; r.port = 443; r.path = path; r.headers = hdrs;
    r.body = (const unsigned char *)body; r.body_len = body ? strlen(body) : 0; r.idle_timeout_s = 15; r.fd = -1;
    lcs_https_handler h = { cap, on_h, on_d };
    return lcs_https_perform(&r, &h, err, 256);
}

static int fails = 0;
#define CHECK(cond, msg) do { printf("%s %s\n", (cond) ? "OK  " : "FAIL", msg); if (!(cond)) fails++; } while (0)

int main(int argc, char **argv) {
    signal(SIGPIPE, SIG_IGN);
    char err[256] = "";
    int n = lcs_https_load_roots(argc > 1 ? argv[1] : "lichess-client-legacy/cacert.pem", err, sizeof err);
    printf("roots loaded: %d %s\n", n, err);
    CHECK(n > 50, "CA bundle parsed");

    cap_t cap; int rc;
    rc = run("GET", "lichess.org", "/api/status", NULL, NULL, &cap, err);
    CHECK(rc == 0 && cap.status == 200, "GET https://lichess.org/api/status -> 200");
    if (rc) printf("   rc=%d err=%s\n", rc, err); else printf("   body: %.80s\n", cap.body);

    const char *tok = getenv("LICHESS_TOKEN");
    if (tok && *tok) {
        char auth[256]; snprintf(auth, sizeof auth, "Authorization: Bearer %s", tok);
        const char *hdrs[] = { auth, "Accept: application/json", NULL };
        rc = run("GET", "lichess.org", "/api/account", hdrs, NULL, &cap, err);
        CHECK(rc == 0 && cap.status == 200 && strstr(cap.body, "\"username\""), "authenticated GET /api/account -> 200 with username");
        if (rc || cap.status != 200) printf("   rc=%d status=%d err=%s\n", rc, cap.status, err);
        else { char *u = strstr(cap.body, "\"username\":\""); if (u) { u += 12; char *e = strchr(u, '"'); if (e) printf("   signed in as: %.*s\n", (int)(e - u), u); } }

        const char *scopes_hdrs[] = { auth, NULL };
        rc = run("GET", "lichess.org", "/api/account/playing", scopes_hdrs, NULL, &cap, err);
        CHECK(rc == 0 && cap.status == 200, "authenticated GET /api/account/playing -> 200 (chunked/length body)");

        // streaming: read a few seconds of the event stream, then abort from the callback
        const char *sh[] = { auth, "Accept: application/x-ndjson", NULL };
        memset(&cap, 0, sizeof cap); cap.limit = 1;
        lcs_https_request r; memset(&r, 0, sizeof r);
        r.method = "GET"; r.host = "lichess.org"; r.port = 443; r.path = "/api/stream/event"; r.headers = sh; r.idle_timeout_s = 20; r.fd = -1;
        lcs_https_handler h = { &cap, on_h, on_d };
        rc = lcs_https_perform(&r, &h, err, sizeof err);
        CHECK(cap.status == 200 && (rc == 0 || rc == LCS_HTTPS_CANCELLED), "event stream opens (200) and streams data");
    } else printf("SKIP authenticated tests (LICHESS_TOKEN not set)\n");

    // Certificate verification must actually reject bad certificates.
    rc = run("GET", "expired.badssl.com", "/", NULL, NULL, &cap, err);
    CHECK(rc == LCS_HTTPS_TLS || rc == LCS_HTTPS_IO, "expired certificate is rejected"); printf("   rc=%d %s\n", rc, err);
    rc = run("GET", "wrong.host.badssl.com", "/", NULL, NULL, &cap, err);
    CHECK(rc == LCS_HTTPS_TLS || rc == LCS_HTTPS_IO, "wrong-hostname certificate is rejected"); printf("   rc=%d %s\n", rc, err);
    rc = run("GET", "self-signed.badssl.com", "/", NULL, NULL, &cap, err);
    CHECK(rc == LCS_HTTPS_TLS || rc == LCS_HTTPS_IO, "self-signed certificate is rejected"); printf("   rc=%d %s\n", rc, err);
    rc = run("GET", "untrusted-root.badssl.com", "/", NULL, NULL, &cap, err);
    CHECK(rc == LCS_HTTPS_TLS || rc == LCS_HTTPS_IO, "untrusted root is rejected"); printf("   rc=%d %s\n", rc, err);
    return fails ? 1 : 0;
}
