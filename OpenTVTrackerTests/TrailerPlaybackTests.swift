import Foundation
import WebKit
import XCTest
@testable import OpenTVTracker

final class TrailerPlaybackTests: XCTestCase {
    func testSupportedYouTubeURLsNormalizeToOnePrivateInlineEmbed() throws {
        let sources = [
            "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            "https://youtu.be/dQw4w9WgXcQ?t=30",
            "https://m.youtube.com/shorts/dQw4w9WgXcQ",
            "https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ"
        ]

        let normalized = try sources.map {
            try XCTUnwrap(TrailerURLNormalizer.urls(for: XCTUnwrap(URL(string: $0))))
        }

        XCTAssertTrue(normalized.allSatisfy {
            $0.embed.absoluteString
                == "https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ?playsinline=1&rel=0"
        })
        XCTAssertTrue(normalized.allSatisfy {
            $0.external.absoluteString == "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
        })
    }

    func testNormalizerRejectsUnsupportedOrMalformedEmbedURLs() throws {
        let rejected = [
            "http://www.youtube.com/watch?v=dQw4w9WgXcQ",
            "https://youtube.example/watch?v=dQw4w9WgXcQ",
            "https://www.youtube.com/watch?v=too-short",
            "https://user:password@www.youtube.com/watch?v=dQw4w9WgXcQ"
        ]

        for source in rejected {
            XCTAssertNil(
                TrailerURLNormalizer.urls(for: try XCTUnwrap(URL(string: source))),
                source
            )
        }
    }

    func testUnsupportedHTTPSDestinationRemainsAnExplicitExternalFallback() throws {
        let source = try XCTUnwrap(URL(string: "https://trailers.example/title/official"))

        XCTAssertNil(TrailerURLNormalizer.urls(for: source))
        XCTAssertEqual(TrailerURLNormalizer.safeExternalURL(source), source)
        XCTAssertNil(
            TrailerURLNormalizer.safeExternalURL(
                try XCTUnwrap(URL(string: "http://trailers.example/title/official"))
            )
        )
        XCTAssertTrue(TrailerPlaybackState.failed.showsFallback)
        XCTAssertFalse(TrailerPlaybackState.loading.showsFallback)
        XCTAssertFalse(TrailerPlaybackState.ready.showsFallback)
    }

    @MainActor
    func testInlinePlayerIdentifiesTheAppToYouTube() throws {
        let url = try XCTUnwrap(URL(string: "https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ"))

        let request = InlineTrailerWebView.request(for: url, bundleIdentifier: "dev.OpenTVTracker.app")

        XCTAssertEqual(request.url, url)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Referer"), "https://dev.opentvtracker.app")
    }

    @MainActor
    func testInlinePlayerBlocksNavigationAwayFromTheEmbedWithoutFailingPlayback() async throws {
        let embedURL = try XCTUnwrap(
            TrailerURLNormalizer.urls(for: XCTUnwrap(URL(string: "https://youtu.be/dQw4w9WgXcQ")))
        ).embed
        let ready = expectation(description: "Embed loads")
        // A blocked navigation must not start, so it can neither fail nor finish.
        let leftEmbed = expectation(description: "Navigation leaves the embed")
        leftEmbed.isInverted = true
        var hasLoaded = false
        let coordinator = InlineTrailerWebView.Coordinator { state in
            if !hasLoaded, state == .ready {
                hasLoaded = true
                ready.fulfill()
            } else {
                leftEmbed.fulfill()
            }
        }
        let webView = WKWebView()
        webView.navigationDelegate = coordinator

        webView.loadHTMLString("<p>Trailer</p>", baseURL: embedURL)
        await fulfillment(of: [ready], timeout: 30)
        _ = try await webView.evaluateJavaScript("window.location.href = 'https://blocked.invalid/'; true")

        await fulfillment(of: [leftEmbed], timeout: 5)
        XCTAssertEqual(webView.url, embedURL)
    }
}
