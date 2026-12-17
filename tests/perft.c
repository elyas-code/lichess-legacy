// Host-side verification of LCSChessCore.h. Run: tests/run.sh
#include "../lichess-client-legacy/LCSChessCore.h"
#include <stdio.h>
typedef struct { const char *fen; int depth; unsigned long long nodes; } T;
int main(void) {
    T t[] = {
      {"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1", 4, 197281ULL},
      {"r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", 3, 97862ULL},   // kiwipete
      {"8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", 4, 43238ULL},                              // pos3 (ep, pins)
      {"r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", 3, 9467ULL},        // pos4 (promo)
      {"rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", 3, 62379ULL},              // pos5
      {"r4rk1/1pp1qppp/p1np1n2/2b1p1B1/2B1P1b1/P1NP1N2/1PP1QPPP/R4RK1 w - - 0 10", 3, 89890ULL},
    };
    int fail = 0;
    for (unsigned i = 0; i < sizeof t / sizeof t[0]; i++) {
        LCSPos p; if (!lcs_set_fen(&p, t[i].fen)) { printf("FEN parse fail %u\n", i); fail++; continue; }
        unsigned long long n = lcs_perft(&p, t[i].depth);
        printf("%s perft(%d)=%llu expected %llu\n", n == t[i].nodes ? "OK  " : "FAIL", t[i].depth, n, t[i].nodes);
        if (n != t[i].nodes) fail++;
    }
    LCSPos p; LCSMove m; lcs_set_start(&p);
    int ok = lcs_parse_uci(&p, "e2e4", &m); lcs_make(&p, m);
    printf("%s uci parse/make e2e4, ep=%d\n", ok ? "OK  " : "FAIL", p.ep); if (!ok) fail++;
    // fool's mate -> checkmate
    lcs_set_start(&p); const char *mv[] = {"f2f3","e7e5","g2g4","d8h4"};
    for (int i = 0; i < 4; i++) { if (!lcs_parse_uci(&p, mv[i], &m)) { printf("FAIL parse %s\n", mv[i]); fail++; break; } lcs_make(&p, m); }
    int mate = lcs_in_check(&p, 1) && !lcs_has_legal_move(&p);
    printf("%s fool's mate detected\n", mate ? "OK  " : "FAIL"); if (!mate) fail++;
    // stalemate
    lcs_set_fen(&p, "7k/5Q2/6K1/8/8/8/8/8 b - - 0 1");
    int stale = !lcs_in_check(&p, 0) && !lcs_has_legal_move(&p);
    printf("%s stalemate detected\n", stale ? "OK  " : "FAIL"); if (!stale) fail++;
    return fail ? 1 : 0;
}
