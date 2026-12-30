# Lichess Legacy

An unofficial Lichess client for iPhone and iPad with for iOS 6.1 and above. It uses Objective-C and UIKit for the interface and C for chess rules and the HTTPS handler.

I do wish I made this run on even older iOS versions, but I am not really experienced with Objective-C, and I didn't really know what I was getting myself into. I do regret not trying to learn, but when I started this project I barely had any time. I even had to take a longass break since I was getting drained by this, and with my return, I did decide to use some AI assistance to finish some stupid bug that was getting to me. Alas, the project is finally complete; however, I won't be discontinuing it, I wish to maintain it so any bugs, issues, suggestions, I will be open to. If you wish to contribute, I can't say anything but go ahead, this is why the project is open source in the first place. Happy chessing!

## Screenshots

| Home | Profile | Daily Puzzle | Study |
| :---: | :---: | :---: | :---: |
| <img src="pictures/photo%201.PNG" alt="Home screen with Quick Play time controls and Casual/Rated switch" width="200"> | <img src="pictures/photo%202.PNG" alt="Profile screen showing account details and ratings" width="200"> | <img src="pictures/photo%203.PNG" alt="Daily Puzzle board after the puzzle is solved" width="200"> | <img src="pictures/photo%204.PNG" alt="Study view of a finished game with local Stockfish analysis" width="200"> |

## Build and run

1. On a Mac, use an Xcode installation with an iOS SDK and toolchain that support the iOS 6.1 deployment target.
2. Open [lichess-client-legacy.xcodeproj](lichess-client-legacy.xcodeproj) and select the `lichess-client-legacy` app target.
3. Choose a compatible simulator or device. For a physical device, configure code signing and provisioning first.
4. Choose **Product -> Run**.

The app connects directly to Lichess over TLS 1.2 using bundled [BearSSL](lichess-client-legacy/bearssl/README-LCS.txt) sources and a [CA certificate bundle](lichess-client-legacy/cacert.pem). No proxy or separate dependency installation is required. You can, however, provide a custom [lila](https://github.com/lichess-org/lila) instance or a proxy for whatever purpose it may be

## Installation
If you do not wish to build this project, you may also just install it, provided on this repo is the compiled IPA file under the releases tab.
You may also install this directly from my Cydia repo, there is only one mirror of this which is under:  

- [cydia.themsovietbois.com](https://cydia.themsovietbois.com)

## Sign in and play

1. Create a [personal Lichess API token](https://lichess.org/account/oauth/token) with the [Play games with board API](https://lichess.org/page/eboards) permission (`board:play`).
2. Open **Sign In**, paste the token into **Personal API Token**, and tap **Save Token**.

**Security:**  The app saves your token in `NSUserDefaults` and displays it in the sign-in field. Use a dedicated token with limited permissions and revoke it on Lichess if you lose the device (Not like anyone is going to steal your lichess account for anything).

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