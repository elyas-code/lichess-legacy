# Lichess Legacy

An unofficial Lichess client for iPhone and iPad with for iOS 6.1 and above. It uses Objective-C and UIKit for the interface and C for chess rules and HTTPS.

## Screenshots

| Home | Profile | Daily Puzzle | Study |
| :---: | :---: | :---: | :---: |
| <img src="pictures/photo%201.PNG" alt="Home screen with Quick Play time controls and Casual/Rated switch" width="200"> | <img src="pictures/photo%202.PNG" alt="Profile screen showing account details and ratings" width="200"> | <img src="pictures/photo%203.PNG" alt="Daily Puzzle board after the puzzle is solved" width="200"> | <img src="pictures/photo%204.PNG" alt="Study view of a finished game with local Stockfish analysis" width="200"> |

## Build and run

1. On a Mac, use an Xcode installation with an iOS SDK and toolchain that support the iOS 6.1 deployment target.
2. Open [lichess-client-legacy.xcodeproj](lichess-client-legacy.xcodeproj) and select the `lichess-client-legacy` app target.
3. Choose a compatible simulator or device. For a physical device, configure code signing and provisioning first.
4. Choose **Product → Run**.

The app connects directly to Lichess over TLS 1.2 using bundled [BearSSL](lichess-client-legacy/bearssl/README-LCS.txt) sources and a [CA certificate bundle](lichess-client-legacy/cacert.pem). No proxy or separate dependency installation is required (however, a proxy or a custom lila server may be provided in settings).

## Sign in and play

1. Create a [personal Lichess API token](https://lichess.org/account/oauth/token) with the [Play games with board API](https://lichess.org/page/eboards) permission (`board:play`). If the page won't load on the legacy device, use a newer browser.
2. Open **Sign In**, paste the token into **Personal API Token**, and tap **Save Token**.
3. Under **Quick Play**, tap **10+0**, **10+5**, **15+10**, or **30+0** to find a casual opponent. Tap the same time control again to cancel the search.

The board opens when a match starts. You can also resume a game from the active games list. The app highlights legal moves, lets you choose a promotion piece, and updates moves and clocks from the Lichess game stream.

**Token security** — The app saves your token in `NSUserDefaults` and displays it in the sign-in field. Use a dedicated token with limited permissions and revoke it on Lichess if you lose the device.

## Run the C tests

Run these commands from the repository root with Bash and GCC. They run independently of Xcode.

```sh
bash tests/run.sh
```

The offline suite checks move generation against known position counts (perft), parses moves, and tests checkmate and stalemate detection.

```sh
bash tests/run-https.sh
```

The HTTPS suite requires network access and pthreads. It loads the bundled certificates, contacts Lichess, and checks that connections to several badssl.com hosts with invalid certificates fail. If you set the optional `LICHESS_TOKEN` environment variable, it also checks account access, ongoing games, and the event stream.
