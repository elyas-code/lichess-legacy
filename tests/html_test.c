#include <stdio.h>
#include <string.h>
#include "../lichess-client-legacy/LCSHTMLDowngrade.h"

static int fails = 0;
static void check(const char *name, const char *in, const char *must, const char *mustnot) {
    size_t n; char *o = lcs_html_downgrade(in, strlen(in), &n);
    if (must && !strstr(o, must)) { printf("FAIL %s: missing '%s'\n%s\n", name, must, o); fails++; }
    if (mustnot && strstr(o, mustnot)) { printf("FAIL %s: still has '%s'\n%s\n", name, mustnot, o); fails++; }
    free(o);
}
int main(int argc, char **argv) {
    if (argc > 1) {   // transform a file
        FILE *f = fopen(argv[1], "rb"); static char b[4<<20]; size_t n = fread(b, 1, sizeof b, f); fclose(f);
        size_t m; char *o = lcs_html_downgrade(b, n, &m); fwrite(o, 1, m, stdout); return 0;
    }
    const char *page = "<!DOCTYPE html><html><head><meta charset=utf-8><link rel=stylesheet href=\"a.css\">"
        "<meta name=viewport content=\"x\"><style>a{b:c}</style><SCRIPT type=module>var x='</div>';</SCRIPT>"
        "<!-- c <script> --></head><body class=\"a>b\"><svg><path/></svg><noscript>no</noscript>"
        "<form action=\"/login\" method=post><input name=username value=\"x>y\"><button class=submit>Go</button></form>"
        "<script>alert(1)</script></body></html>";
    check("script", page, "<form action=\"/login\"", "alert");
    check("style", page, LCS_MOBILE_CSS, "a{b:c}");
    check("link", page, "<meta charset=utf-8>", "a.css");
    check("viewport once", page, "maximum-scale=1", "content=\"x\"");
    check("svg", page, "<body class=\"a>b\">", "<path");
    check("noscript", page, "Go</button>", ">no<");
    check("comment", page, "<body", "c <script>");
    check("quoted gt", page, "value=\"x>y\"", NULL);
    check("fragment", "<p>hi</p>", "<p>hi</p>", NULL);
    check("unterminated script", "<html><head></head><body>ok<script>zzq", "ok", "zzq");
    printf(fails ? "HTML FAILED\n" : "HTML OK\n");
    return fails != 0;
}
