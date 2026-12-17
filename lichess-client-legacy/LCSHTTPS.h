//
//  LCSHTTPS.h
//  lichess-client-legacy
//
//  Minimal blocking HTTPS/1.1 client on BearSSL (TLS 1.2, modern ciphers,
//  certificate chain + hostname verification against a bundled CA file).
//  Pure C so it can be tested on any host (tests/https_test.c).
//

#ifndef LCSHTTPS_H
#define LCSHTTPS_H

#include <stddef.h>

typedef struct {
    const char *method;                  // "GET", "POST", ...
    const char *host;                    // "lichess.org"
    int port;                            // 443
    const char *path;                    // "/api/account?x=y"
    const char *const *headers;          // NULL-terminated "Name: value" lines, or NULL
    const unsigned char *body;           // may be NULL
    size_t body_len;
    int idle_timeout_s;                  // max seconds without any network progress
    volatile int cancel;                 // set non-zero (from another thread) to abort
    volatile int fd;                     // socket while connected, else -1 (shutdown() it to unblock)
} lcs_https_request;

typedef struct {
    void *ctx;
    // Called once. raw_headers = "Name: value\r\n..." (without status line). Return 0 to continue.
    int (*on_headers)(void *ctx, int status, const char *raw_headers, size_t len);
    // Called for each piece of the (de-chunked) body. Return 0 to continue.
    int (*on_data)(void *ctx, const unsigned char *data, size_t len);
} lcs_https_handler;

#define LCS_HTTPS_OK        0
#define LCS_HTTPS_CANCELLED 1
#define LCS_HTTPS_CONNECT   2   // DNS / TCP failure
#define LCS_HTTPS_TLS       3   // handshake / certificate failure
#define LCS_HTTPS_IO        4   // I/O or protocol error after connecting

// Loads trusted root certificates from a PEM bundle. Returns number of roots loaded (>0) or <=0 on error.
// Safe to call more than once; the first successful call wins.
int lcs_https_load_roots(const char *pem_path, char *err, size_t errlen);

// Number of trusted roots currently loaded.
int lcs_https_root_count(void);

// Performs the request, streaming the response through the handler. Blocking.
int lcs_https_perform(lcs_https_request *req, const lcs_https_handler *h, char *err, size_t errlen);

#endif
