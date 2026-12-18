// Host test for lcs_san / lcs_parse_san: replays a game, round-trips every move.
#include "../lichess-client-legacy/LCSChessCore.h"
static int fails = 0;
static void expect(const char *fen, const char *uci, const char *san) {
    LCSPos p; LCSMove m; char b[16];
    if (!lcs_set_fen(&p, fen) || !lcs_parse_uci(&p, uci, &m)) { printf("FAIL setup %s\n", uci); fails++; return; }
    lcs_san(&p, m, b);
    LCSMove r;
    int ok = strcmp(b, san) == 0 && lcs_parse_san(&p, san, &r) && r.from == m.from && r.to == m.to && r.promo == m.promo;
    if (!ok) { printf("FAIL %s: got %s want %s\n", uci, b, san); fails++; }
}
int main(void) {
    const char *S = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";
    expect(S, "e2e4", "e4"); expect(S, "g1f3", "Nf3");
    expect("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1", "e1g1", "O-O");
    expect("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1", "e1c1", "O-O-O");
    expect("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1", "a1a8", "Rxa8+");
    expect("4k3/8/8/8/8/8/8/R3K2R w - - 0 1", "a1d1", "Rd1");
    expect("4k3/8/8/8/8/8/8/R3K2R w - - 0 1", "h1f1", "Rf1");
    expect("4k3/P7/8/8/8/8/8/4K3 w - - 0 1", "a7a8q", "a8=Q+");
    expect("4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1", "e5d6", "exd6");
    expect("3k4/8/8/8/8/8/8/R2K3R w - - 0 1", "a1a8", "Ra8+");
    expect("7k/5Q2/6K1/8/8/8/8/8 w - - 0 1", "f7g7", "Qg7#");
    expect("4k3/8/8/8/8/8/8/R3K2R w - - 0 1", "e1e2", "Ke2");
    expect("4k3/8/8/R6R/8/8/8/4K3 w - - 0 1", "a5e5", "Rae5+");
    expect("4k3/8/8/8/Q6Q/8/8/Q3K3 w - - 0 1", "a4e4", "Qae4+");
    { LCSPos p; char f[100]; lcs_set_start(&p); lcs_fen(&p, f);
      if (strcmp(f, S) != 0) { printf("FAIL fen %s\n", f); fails++; } }
    printf(fails ? "SAN FAILED\n" : "SAN OK\n");
    return fails != 0;
}
