//
//  LCSChessCore.h
//  lichess-client-legacy
//
//  Pure C chess rules (no Foundation) so it can be perft-tested on any host.
//  Square index = row * 8 + col, row 0 = rank 8 (top of the board for white).
//  Pieces: 'P','N','B','R','Q','K' white, lowercase black, '.' empty.
//

#ifndef LCSChessCore_h
#define LCSChessCore_h

#include <string.h>
#include <stdlib.h>
#include <stdio.h>

#define LCS_WK 1
#define LCS_WQ 2
#define LCS_BK 4
#define LCS_BQ 8

typedef struct {
    char b[64];
    int  white;      // 1 if white to move
    int  castle;     // LCS_* bitmask
    int  ep;         // en passant target square or -1
    int  halfmove;
    int  fullmove;
} LCSPos;

typedef struct {
    unsigned char from;
    unsigned char to;
    char promo;      // 0, or lowercase 'q','r','b','n'
} LCSMove;

static inline int lcs_is_white(char p) { return p >= 'A' && p <= 'Z'; }
static inline int lcs_is_black(char p) { return p >= 'a' && p <= 'z'; }

static inline void lcs_set_start(LCSPos *p) {
    static const char *rows[8] = {"rnbqkbnr","pppppppp","........","........",
                                  "........","........","PPPPPPPP","RNBQKBNR"};
    for (int r = 0; r < 8; r++) for (int c = 0; c < 8; c++) p->b[r*8+c] = rows[r][c];
    p->white = 1; p->castle = 15; p->ep = -1; p->halfmove = 0; p->fullmove = 1;
}

// Returns 1 on success. Accepts partial FENs (placement only is enough).
static inline int lcs_set_fen(LCSPos *p, const char *fen) {
    memset(p->b, '.', 64);
    p->white = 1; p->castle = 0; p->ep = -1; p->halfmove = 0; p->fullmove = 1;
    int r = 0, c = 0;
    const char *s = fen;
    for (; *s && *s != ' '; s++) {
        if (*s == '/') { r++; c = 0; continue; }
        if (*s >= '1' && *s <= '8') { c += *s - '0'; continue; }
        if (!strchr("PNBRQKpnbrqk", *s) || r > 7 || c > 7) return 0;
        p->b[r*8+c] = *s; c++;
    }
    if (r != 7) return 0;
    if (*s == ' ') s++;
    if (*s) { p->white = (*s != 'b'); while (*s && *s != ' ') s++; if (*s == ' ') s++; }
    if (*s) {
        if (*s == '-') { s++; }
        else for (; *s && *s != ' '; s++) {
            if (*s == 'K') p->castle |= LCS_WK; else if (*s == 'Q') p->castle |= LCS_WQ;
            else if (*s == 'k') p->castle |= LCS_BK; else if (*s == 'q') p->castle |= LCS_BQ;
        }
        if (*s == ' ') s++;
    }
    if (*s) {
        if (*s != '-' && s[1]) {
            int col = s[0] - 'a', rank = s[1] - '0';
            if (col >= 0 && col < 8 && rank >= 1 && rank <= 8) p->ep = (8 - rank) * 8 + col;
            s += 2;
        } else if (*s == '-') s++;
        if (*s == ' ') s++;
    }
    if (*s) { p->halfmove = atoi(s); while (*s && *s != ' ') s++; if (*s == ' ') s++; }
    if (*s) { p->fullmove = atoi(s); if (p->fullmove < 1) p->fullmove = 1; }
    return 1;
}

// Is square `sq` attacked by the given side?
static inline int lcs_attacked(const LCSPos *p, int sq, int by_white) {
    int r = sq / 8, c = sq % 8;
    static const int kn[8][2] = {{-2,-1},{-2,1},{-1,-2},{-1,2},{1,-2},{1,2},{2,-1},{2,1}};
    static const int kg[8][2] = {{-1,-1},{-1,0},{-1,1},{0,-1},{0,1},{1,-1},{1,0},{1,1}};
    char pawn = by_white ? 'P' : 'p', knight = by_white ? 'N' : 'n', king = by_white ? 'K' : 'k';
    char bishop = by_white ? 'B' : 'b', rook = by_white ? 'R' : 'r', queen = by_white ? 'Q' : 'q';
    // pawns: white pawns attack toward row-1, so an attacker sits at row+1
    int pr = by_white ? r + 1 : r - 1;
    if (pr >= 0 && pr < 8) {
        if (c > 0 && p->b[pr*8 + c-1] == pawn) return 1;
        if (c < 7 && p->b[pr*8 + c+1] == pawn) return 1;
    }
    for (int i = 0; i < 8; i++) {
        int rr = r + kn[i][0], cc = c + kn[i][1];
        if (rr >= 0 && rr < 8 && cc >= 0 && cc < 8 && p->b[rr*8+cc] == knight) return 1;
        rr = r + kg[i][0]; cc = c + kg[i][1];
        if (rr >= 0 && rr < 8 && cc >= 0 && cc < 8 && p->b[rr*8+cc] == king) return 1;
    }
    for (int i = 0; i < 8; i++) {
        int dr = kg[i][0], dc = kg[i][1], diag = (dr != 0 && dc != 0);
        int rr = r + dr, cc = c + dc;
        while (rr >= 0 && rr < 8 && cc >= 0 && cc < 8) {
            char q = p->b[rr*8+cc];
            if (q != '.') {
                if (q == queen || q == (diag ? bishop : rook)) return 1;
                break;
            }
            rr += dr; cc += dc;
        }
    }
    return 0;
}

static inline int lcs_find_king(const LCSPos *p, int white) {
    char k = white ? 'K' : 'k';
    for (int i = 0; i < 64; i++) if (p->b[i] == k) return i;
    return -1;
}

static inline int lcs_in_check(const LCSPos *p, int white) {
    int k = lcs_find_king(p, white);
    return k >= 0 && lcs_attacked(p, k, !white);
}

// Applies a move (assumed pseudo-legal) and flips the side to move.
static inline void lcs_make(LCSPos *p, LCSMove m) {
    char pc = p->b[m.from], cap = p->b[m.to];
    int white = lcs_is_white(pc);
    int fr = m.from / 8, fc = m.from % 8, tr = m.to / 8, tc = m.to % 8;
    int isPawn = (pc == 'P' || pc == 'p'), isKing = (pc == 'K' || pc == 'k');

    p->b[m.to] = pc; p->b[m.from] = '.';
    if (isPawn && m.to == p->ep && cap == '.' && fc != tc)       // en passant
        p->b[fr*8 + tc] = '.';
    if (isKing && abs(tc - fc) == 2) {                           // castling: move rook
        if (tc > fc) { p->b[tr*8+5] = p->b[tr*8+7]; p->b[tr*8+7] = '.'; }
        else         { p->b[tr*8+3] = p->b[tr*8+0]; p->b[tr*8+0] = '.'; }
    }
    if (isPawn && (tr == 0 || tr == 7)) {                        // promotion
        char pr = m.promo ? m.promo : 'q';
        p->b[m.to] = white ? (char)(pr - 32) : pr;
    }
    // castling rights
    if (pc == 'K') p->castle &= ~(LCS_WK | LCS_WQ);
    if (pc == 'k') p->castle &= ~(LCS_BK | LCS_BQ);
    if (m.from == 63 || m.to == 63) p->castle &= ~LCS_WK;
    if (m.from == 56 || m.to == 56) p->castle &= ~LCS_WQ;
    if (m.from == 7  || m.to == 7)  p->castle &= ~LCS_BK;
    if (m.from == 0  || m.to == 0)  p->castle &= ~LCS_BQ;
    // en passant target
    p->ep = (isPawn && abs(tr - fr) == 2) ? ((fr + tr) / 2) * 8 + fc : -1;
    p->halfmove = (isPawn || cap != '.') ? 0 : p->halfmove + 1;
    if (!p->white) p->fullmove++;
    p->white = !p->white;
}

static inline void lcs_add(LCSMove *out, int *n, int from, int to, char promo) {
    out[*n].from = (unsigned char)from; out[*n].to = (unsigned char)to; out[*n].promo = promo; (*n)++;
}

static inline void lcs_add_pawn(LCSMove *out, int *n, int from, int to) {
    int tr = to / 8;
    if (tr == 0 || tr == 7) {
        lcs_add(out, n, from, to, 'q'); lcs_add(out, n, from, to, 'r');
        lcs_add(out, n, from, to, 'b'); lcs_add(out, n, from, to, 'n');
    } else lcs_add(out, n, from, to, 0);
}

// Generates all fully legal moves for the side to move. `out` needs room for 256.
static inline int lcs_legal_moves(const LCSPos *p, LCSMove *out) {
    LCSMove pseudo[256]; int np = 0, n = 0;
    int white = p->white;
    static const int kn[8][2] = {{-2,-1},{-2,1},{-1,-2},{-1,2},{1,-2},{1,2},{2,-1},{2,1}};
    static const int kg[8][2] = {{-1,-1},{-1,0},{-1,1},{0,-1},{0,1},{1,-1},{1,0},{1,1}};
    for (int sq = 0; sq < 64; sq++) {
        char pc = p->b[sq];
        if (pc == '.' || lcs_is_white(pc) != white) continue;
        int r = sq / 8, c = sq % 8;
        char u = white ? pc : (char)(pc - 32);
        if (u == 'P') {
            int dir = white ? -1 : 1, start = white ? 6 : 1;
            int r1 = r + dir;
            if (r1 >= 0 && r1 < 8) {
                if (p->b[r1*8+c] == '.') {
                    lcs_add_pawn(pseudo, &np, sq, r1*8+c);
                    if (r == start && p->b[(r+2*dir)*8+c] == '.') lcs_add(pseudo, &np, sq, (r+2*dir)*8+c, 0);
                }
                for (int dc = -1; dc <= 1; dc += 2) {
                    int cc = c + dc; if (cc < 0 || cc > 7) continue;
                    int to = r1*8+cc; char t = p->b[to];
                    if ((t != '.' && lcs_is_white(t) != white) || to == p->ep) lcs_add_pawn(pseudo, &np, sq, to);
                }
            }
        } else if (u == 'N' || u == 'K') {
            const int (*d)[2] = (u == 'N') ? kn : kg;
            for (int i = 0; i < 8; i++) {
                int rr = r + d[i][0], cc = c + d[i][1];
                if (rr < 0 || rr > 7 || cc < 0 || cc > 7) continue;
                char t = p->b[rr*8+cc];
                if (t != '.' && lcs_is_white(t) == white) continue;
                lcs_add(pseudo, &np, sq, rr*8+cc, 0);
            }
            if (u == 'K') {
                int home = white ? 60 : 4, ks = white ? LCS_WK : LCS_BK, qs = white ? LCS_WQ : LCS_BQ;
                char rk = white ? 'R' : 'r';
                if (sq == home && !lcs_attacked(p, home, !white)) {
                    if ((p->castle & ks) && p->b[home+1] == '.' && p->b[home+2] == '.' && p->b[home+3] == rk &&
                        !lcs_attacked(p, home+1, !white) && !lcs_attacked(p, home+2, !white))
                        lcs_add(pseudo, &np, sq, home+2, 0);
                    if ((p->castle & qs) && p->b[home-1] == '.' && p->b[home-2] == '.' && p->b[home-3] == '.' &&
                        p->b[home-4] == rk &&
                        !lcs_attacked(p, home-1, !white) && !lcs_attacked(p, home-2, !white))
                        lcs_add(pseudo, &np, sq, home-2, 0);
                }
            }
        } else {
            for (int i = 0; i < 8; i++) {
                int dr = kg[i][0], dc = kg[i][1], diag = (dr != 0 && dc != 0);
                if (u == 'B' && !diag) continue;
                if (u == 'R' && diag) continue;
                int rr = r + dr, cc = c + dc;
                while (rr >= 0 && rr < 8 && cc >= 0 && cc < 8) {
                    char t = p->b[rr*8+cc];
                    if (t != '.' && lcs_is_white(t) == white) break;
                    lcs_add(pseudo, &np, sq, rr*8+cc, 0);
                    if (t != '.') break;
                    rr += dr; cc += dc;
                }
            }
        }
    }
    for (int i = 0; i < np; i++) {
        LCSPos q = *p; lcs_make(&q, pseudo[i]);
        if (!lcs_in_check(&q, white)) out[n++] = pseudo[i];
    }
    return n;
}

static inline int lcs_has_legal_move(const LCSPos *p) {
    LCSMove m[256]; return lcs_legal_moves(p, m) > 0;
}

// Finds the legal move matching from/to (+promo). Returns 1 if found.
static inline int lcs_find_move(const LCSPos *p, int from, int to, char promo, LCSMove *found) {
    LCSMove m[256]; int n = lcs_legal_moves(p, m);
    for (int i = 0; i < n; i++) {
        if (m[i].from == from && m[i].to == to && (m[i].promo == 0 || m[i].promo == (promo ? promo : 'q'))) {
            *found = m[i]; return 1;
        }
    }
    return 0;
}

// "e2e4", "e7e8q". Returns 1 if the string is a legal move in `p`.
static inline int lcs_parse_uci(const LCSPos *p, const char *s, LCSMove *out) {
    if (!s || strlen(s) < 4) return 0;
    int fc = s[0]-'a', fr = 8-(s[1]-'0'), tc = s[2]-'a', tr = 8-(s[3]-'0');
    if (fc < 0 || fc > 7 || tc < 0 || tc > 7 || fr < 0 || fr > 7 || tr < 0 || tr > 7) return 0;
    char promo = (strlen(s) >= 5) ? s[4] : 0;
    return lcs_find_move(p, fr*8+fc, tr*8+tc, promo, out);
}

static inline void lcs_move_to_uci(LCSMove m, char *buf /* >= 6 */) {
    buf[0] = 'a' + m.from % 8; buf[1] = '0' + (8 - m.from / 8);
    buf[2] = 'a' + m.to % 8;   buf[3] = '0' + (8 - m.to / 8);
    if (m.promo) { buf[4] = m.promo; buf[5] = 0; } else buf[4] = 0;
}

static inline unsigned long long lcs_perft(const LCSPos *p, int depth) {
    if (depth == 0) return 1;
    LCSMove m[256]; int n = lcs_legal_moves(p, m);
    if (depth == 1) return (unsigned long long)n;
    unsigned long long total = 0;
    for (int i = 0; i < n; i++) { LCSPos q = *p; lcs_make(&q, m[i]); total += lcs_perft(&q, depth - 1); }
    return total;
}

// ---- SAN ---------------------------------------------------------------

// Writes standard algebraic notation of legal move m (e.g. "Nbd7", "exd5", "O-O", "e8=Q+").
// buf >= 12 bytes.
static inline void lcs_san(const LCSPos *p, LCSMove m, char *buf) {
    char piece = p->b[m.from];
    char up = (piece >= 'a' && piece <= 'z') ? (char)(piece - 32) : piece;
    int n = 0;
    int capture = (p->b[m.to] != '.') || (up == 'P' && m.from % 8 != m.to % 8);
    if (up == 'K' && (m.to % 8 - m.from % 8 == 2 || m.from % 8 - m.to % 8 == 2)) {
        const char *c = (m.to % 8 > m.from % 8) ? "O-O" : "O-O-O";
        while (*c) buf[n++] = *c++;
    } else {
        if (up == 'P') {
            if (capture) { buf[n++] = 'a' + m.from % 8; buf[n++] = 'x'; }
        } else {
            buf[n++] = up;
            LCSMove all[256]; int cnt = lcs_legal_moves(p, all);
            int clash = 0, sameFile = 0, sameRank = 0;
            for (int i = 0; i < cnt; i++) {
                if (all[i].to == m.to && all[i].from != m.from && p->b[all[i].from] == piece) {
                    clash = 1;
                    if (all[i].from % 8 == m.from % 8) sameFile = 1;
                    if (all[i].from / 8 == m.from / 8) sameRank = 1;
                }
            }
            if (clash) {
                if (!sameFile) buf[n++] = 'a' + m.from % 8;
                else if (!sameRank) buf[n++] = '0' + (8 - m.from / 8);
                else { buf[n++] = 'a' + m.from % 8; buf[n++] = '0' + (8 - m.from / 8); }
            }
            if (capture) buf[n++] = 'x';
        }
        if (up == 'P' && !capture) { /* nothing */ }
        buf[n++] = 'a' + m.to % 8;
        buf[n++] = '0' + (8 - m.to / 8);
        if (m.promo) { buf[n++] = '='; buf[n++] = (char)(m.promo - 32); }
    }
    LCSPos q = *p; lcs_make(&q, m);
    if (lcs_in_check(&q, q.white)) buf[n++] = lcs_has_legal_move(&q) ? '+' : '#';
    buf[n] = 0;
}

// Parses SAN (tolerates missing x/=, +/#/!/? suffixes, 0-0 for castling).
// Returns 1 and sets *out if it names exactly one legal move.
static inline int lcs_parse_san(const LCSPos *p, const char *s, LCSMove *out) {
    char want[24]; int w = 0;
    for (; *s && w < 20; s++) {
        char c = *s;
        if (c == '+' || c == '#' || c == '!' || c == '?' || c == 'x' || c == '=' || c == ':' || c == '-' ) {
            if (c == '-') want[w++] = c;
            continue;
        }
        if (c == '0') c = 'O';
        want[w++] = c;
    }
    want[w] = 0;
    // normalise "O-O" forms: keep dashes only for castling
    if (!(want[0] == 'O')) { char t[24]; int k = 0; for (int i = 0; want[i]; i++) if (want[i] != '-') t[k++] = want[i]; t[k] = 0; strcpy(want, t); }
    LCSMove all[256]; int cnt = lcs_legal_moves(p, all);
    int found = -1;
    for (int i = 0; i < cnt; i++) {
        char san[16], norm[16]; int k = 0;
        lcs_san(p, all[i], san);
        for (int j = 0; san[j]; j++) {
            char c = san[j];
            if (c == '+' || c == '#' || c == 'x' || c == '=') continue;
            norm[k++] = c;
        }
        norm[k] = 0;
        if (strcmp(norm, want) == 0) { if (found >= 0) return 0; found = i; }
    }
    if (found < 0) return 0;
    *out = all[found];
    return 1;
}

// Writes the FEN of p (buf >= 100 bytes).
static inline void lcs_fen(const LCSPos *p, char *buf) {
    int n = 0;
    for (int r = 0; r < 8; r++) {
        int empty = 0;
        for (int c = 0; c < 8; c++) {
            char ch = p->b[r*8+c];
            if (ch == '.') { empty++; continue; }
            if (empty) { buf[n++] = '0' + empty; empty = 0; }
            buf[n++] = ch;
        }
        if (empty) buf[n++] = '0' + empty;
        if (r < 7) buf[n++] = '/';
    }
    buf[n++] = ' '; buf[n++] = p->white ? 'w' : 'b'; buf[n++] = ' ';
    if (!p->castle) buf[n++] = '-';
    else {
        if (p->castle & LCS_WK) buf[n++] = 'K';
        if (p->castle & LCS_WQ) buf[n++] = 'Q';
        if (p->castle & LCS_BK) buf[n++] = 'k';
        if (p->castle & LCS_BQ) buf[n++] = 'q';
    }
    buf[n++] = ' ';
    if (p->ep >= 0) { buf[n++] = 'a' + p->ep % 8; buf[n++] = '0' + (8 - p->ep / 8); }
    else buf[n++] = '-';
    n += sprintf(buf + n, " %d %d", p->halfmove, p->fullmove);
    buf[n] = 0;
}

#endif
