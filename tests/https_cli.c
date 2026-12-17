// Tiny CLI over LCSHTTPS for manual API experiments from the host.
// usage: https_cli METHOD URL-PATH [body] [-H "Name: value"]...   (host fixed: lichess.org)
// LICHESS_TOKEN (env) is sent as a Bearer token and never printed.
#include "../lichess-client-legacy/LCSHTTPS.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <signal.h>
static int on_h(void *c, int st, const char *h, size_t n) { (void)c; (void)h; (void)n; printf("HTTP %d\n", st); return (getenv("LCS_CLI_ABORT") && st == 200) ? 1 : 0; }
static int on_d(void *c, const unsigned char *d, size_t n) { (void)c; fwrite(d, 1, n, stdout); return 0; }
int main(int argc, char **argv) {
    signal(SIGPIPE, SIG_IGN);
    if (argc < 3) { fprintf(stderr, "usage\n"); return 2; }
    char err[256] = "";
    if (lcs_https_load_roots("lichess-client-legacy/cacert.pem", err, sizeof err) <= 0) { fprintf(stderr, "%s\n", err); return 2; }
    const char *hdrs[16]; int nh = 0; const char *body = NULL; char auth[256];
    const char *tok = getenv("LICHESS_TOKEN");
    if (tok && *tok) { snprintf(auth, sizeof auth, "Authorization: Bearer %s", tok); hdrs[nh++] = auth; }
    for (int i = 3; i < argc; i++) {
        if (!strcmp(argv[i], "-H") && i + 1 < argc) hdrs[nh++] = argv[++i]; else body = argv[i];
    }
    hdrs[nh] = NULL;
    lcs_https_request r; memset(&r, 0, sizeof r);
    r.method = argv[1]; r.host = "lichess.org"; r.port = 443; r.path = argv[2]; r.headers = hdrs;
    r.body = (const unsigned char *)body; r.body_len = body ? strlen(body) : 0; r.idle_timeout_s = 20; r.fd = -1;
    lcs_https_handler h = { NULL, on_h, on_d };
    int rc = lcs_https_perform(&r, &h, err, sizeof err);
    printf("\n[rc=%d %s]\n", rc, err);
    return rc;
}
