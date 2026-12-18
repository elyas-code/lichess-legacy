Stockfish 8 (official-stockfish/Stockfish tag sf_8), GPLv3 - see Copying.txt.
Unmodified except: main.cpp was renamed to lcs_stockfish_main.cpp (main() -> lcs_stockfish_main())
so LCSEngine.mm can run the engine on a background thread with in-memory UCI streams.
syzygy/tbcore.cpp is #included by tbprobe.cpp and is not compiled on its own.
Built with -O2 -DNDEBUG -DNO_PREFETCH (set per file in the Xcode project).
Also changed: std::atomic_bool -> std::atomic<bool> (old libc++ on the iOS 6 SDK lacks the typedef).
