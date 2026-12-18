//
//  LCSHTMLDowngrade.h
//  lichess-client-legacy
//
//  Rewrites lichess.org HTML pages so they work in iOS 6's WebKit: removes scripts, site
//  stylesheets, SVG, comments and other things it cannot handle, and injects a small mobile
//  stylesheet and viewport. Pure C so it can be tested on any host (tests/html_test.c).
//

#ifndef LCSHTMLDOWNGRADE_H
#define LCSHTMLDOWNGRADE_H

#include <stdlib.h>
#include <string.h>
#include <ctype.h>

#define LCS_MOBILE_CSS \
    "html,body{margin:0;padding:0;background:#fff;color:#222;font:16px/1.45 Helvetica,Arial,sans-serif;-webkit-text-size-adjust:100%}" \
    "body{padding:14px}" \
    "#top,header,footer,nav,#blind-mode,.blind-mode,.site-buttons,#friend_box,#clinput,.sub-nav,.auth-tabs .register,.password-reveal,.toggle-password,.cookie-notice,.noscript,.flair,.ads,#reconnecting,.none,.auth-tabs,.auth__brand,.cf-turnstile,.cf-turnstile-error,.button__verifying,.text-clear,#network-status,.hbg,.fullscreen-toggle,.fullscreen-mask{display:none!important}" \
    ".or-separator{text-align:center;color:#777;margin:8px 0}.form-check__container{display:block;margin:12px 0}.form-check__input,.form-check__container label.form-label{display:inline-block;vertical-align:middle;margin:0 6px 0 0}.form-check__label{display:none!important}" \
    "h1,h2{font-size:22px;margin:10px 0 14px;font-weight:bold}h3{font-size:18px}" \
    "p,li,.form-help,small{font-size:15px;color:#444}" \
    "form,.form3,.form-group{margin:0 0 14px}" \
    "label,.form-label{display:block;font-weight:bold;margin:12px 0 5px}" \
    "input[type=text],input[type=password],input[type=email],input[type=number],input[type=search],input:not([type]),textarea,select{display:block;width:100%;-webkit-box-sizing:border-box;box-sizing:border-box;font-size:17px;padding:11px;border:1px solid #999;border-radius:7px;background:#fff;color:#000}" \
    "button,button:empty{display:none!important}" \
    "button.submit,button[type=submit],.button,input[type=submit]{display:block!important;width:100%;-webkit-box-sizing:border-box;box-sizing:border-box;font-size:17px;font-weight:bold;text-align:center;text-decoration:none;padding:13px;margin:10px 0;border:0;border-radius:7px;background:#3893e8;color:#fff}" \
    ".button-red,.button-negative,.button-empty,button.button-empty{background:#e5e5e5;color:#333}" \
    "a{color:#1a6fc4}img{max-width:100%}ul{padding-left:22px}table{width:100%}" \
    ".error,.form-group .error,.error-box{color:#b00;font-weight:bold}" \
    "input[type=checkbox],input[type=radio]{display:inline-block;width:auto;margin-right:8px}"

#define LCS_MOBILE_HEAD \
    "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1,maximum-scale=1\">" \
    "<style>" LCS_MOBILE_CSS "</style>"

typedef struct { char *p; size_t n, cap; } lcs_hbuf;

static void lcs_hbuf_add(lcs_hbuf *b, const char *s, size_t n) {
    if (b->n + n + 1 > b->cap) {
        size_t c = b->cap ? b->cap : 4096;
        while (c < b->n + n + 1) c *= 2;
        b->p = (char *)realloc(b->p, c);
        b->cap = c;
    }
    memcpy(b->p + b->n, s, n);
    b->n += n;
    b->p[b->n] = 0;
}

// Case-insensitive: does `lit` occur at s (within [s, end))?
static int lcs_h_at(const char *s, const char *end, const char *lit) {
    while (*lit) {
        if (s >= end || tolower((unsigned char)*s) != tolower((unsigned char)*lit)) return 0;
        s++; lit++;
    }
    return 1;
}

static const char *lcs_h_find(const char *s, const char *end, const char *lit) {
    for (; s < end; s++) if (lcs_h_at(s, end, lit)) return s;
    return NULL;
}

// End of the tag starting at `s` ('<'): pointer just past the closing '>', honouring quoted values.
static const char *lcs_h_tag_end(const char *s, const char *end) {
    char q = 0;
    for (s++; s < end; s++) {
        if (q) { if (*s == q) q = 0; }
        else if (*s == '"' || *s == '\'') q = *s;
        else if (*s == '>') return s + 1;
    }
    return end;
}

// Is the tag text [s, e) for element `name` (no leading '/')?
static int lcs_h_is(const char *s, const char *e, const char *name) {
    size_t l = strlen(name);
    if (!lcs_h_at(s + 1, e, name)) return 0;
    char c = (s + 1 + l < e) ? s[1 + l] : '>';
    return c == '>' || c == '/' || isspace((unsigned char)c);
}

// Returns a malloc'd NUL-terminated copy of the rewritten page (free() it); *outlen = its length.
static char *lcs_html_downgrade(const char *in, size_t n, size_t *outlen) {
    lcs_hbuf out = {0, 0, 0};
    const char *i = in, *end = in + n;
    int injected = 0;
    static const char *const dropBlocks[] = { "script", "style", "noscript", "svg", "template", "iframe", NULL };

    while (i < end) {
        if (*i != '<') {
            const char *lt = (const char *)memchr(i, '<', (size_t)(end - i));
            if (!lt) lt = end;
            lcs_hbuf_add(&out, i, (size_t)(lt - i));
            i = lt;
            continue;
        }
        if (lcs_h_at(i, end, "<!--")) {
            const char *c = lcs_h_find(i + 4, end, "-->");
            i = c ? c + 3 : end;
            continue;
        }
        const char *te = lcs_h_tag_end(i, end);

        int dropped = 0;
        for (int k = 0; dropBlocks[k] && !dropped; k++) {
            if (!lcs_h_is(i, te, dropBlocks[k])) continue;
            char closer[24];
            closer[0] = '<'; closer[1] = '/'; closer[2] = 0;
            strcat(closer, dropBlocks[k]);
            const char *c = lcs_h_find(te, end, closer);
            if (c) { const char *ce = lcs_h_tag_end(c, end); i = ce; }
            else i = end;
            dropped = 1;
        }
        if (dropped) continue;

        if (lcs_h_is(i, te, "link") || lcs_h_is(i, te, "base")) { i = te; continue; }
        if (lcs_h_is(i, te, "meta") &&
            (lcs_h_find(i, te, "viewport") || lcs_h_find(i, te, "content-security-policy"))) { i = te; continue; }

        if (!injected && lcs_h_at(i, end, "</head")) {
            lcs_hbuf_add(&out, LCS_MOBILE_HEAD, strlen(LCS_MOBILE_HEAD));
            injected = 1;
        } else if (!injected && lcs_h_is(i, te, "body")) {
            lcs_hbuf_add(&out, LCS_MOBILE_HEAD, strlen(LCS_MOBILE_HEAD));
            injected = 1;
        }
        lcs_hbuf_add(&out, i, (size_t)(te - i));
        i = te;
    }
    if (!injected) {      // fragment without head/body
        lcs_hbuf pre = {0, 0, 0};
        lcs_hbuf_add(&pre, LCS_MOBILE_HEAD, strlen(LCS_MOBILE_HEAD));
        lcs_hbuf_add(&pre, out.p ? out.p : "", out.n);
        free(out.p);
        out = pre;
    }
    if (!out.p) lcs_hbuf_add(&out, "", 0);
    if (outlen) *outlen = out.n;
    return out.p;
}

#endif
