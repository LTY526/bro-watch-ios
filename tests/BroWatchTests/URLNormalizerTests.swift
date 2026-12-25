import Foundation
import XCTest
@testable import BroWatch

final class URLNormalizerTests: XCTestCase {
    func testNormalizeAcceptsValidHTTPAndHTTPSOrigins() throws {
        XCTAssertEqual(
            try URLNormalizer.normalize("  HTTPS://Watch.Example.COM/  "),
            "https://watch.example.com"
        )
        XCTAssertEqual(
            try URLNormalizer.normalize("http://192.168.1.50:8080/"),
            "http://192.168.1.50:8080"
        )
        XCTAssertEqual(
            try URLNormalizer.normalize("http://watch.local:80"),
            "http://watch.local"
        )
        XCTAssertEqual(
            try URLNormalizer.normalize("https://watch.example.com:443/"),
            "https://watch.example.com"
        )
        XCTAssertEqual(
            try URLNormalizer.normalize("http://[::1]:8080"),
            "http://[::1]:8080"
        )
    }

    func testNormalizeRejectsInvalidSchemesPathsQueriesFragmentsAndCredentials() {
        XCTAssertThrowsError(try URLNormalizer.normalize("   ")) { error in
            XCTAssertEqual(error as? URLNormalizationError, .empty)
        }
        XCTAssertThrowsError(try URLNormalizer.normalize("watch.example.com")) { error in
            XCTAssertEqual(error as? URLNormalizationError, .missingOrInvalidScheme)
        }
        XCTAssertThrowsError(try URLNormalizer.normalize("ftp://watch.example.com")) { error in
            XCTAssertEqual(error as? URLNormalizationError, .missingOrInvalidScheme)
        }
        XCTAssertThrowsError(try URLNormalizer.normalize("https://user:pass@watch.example.com")) { error in
            XCTAssertEqual(error as? URLNormalizationError, .credentialsNotAllowed)
        }
        XCTAssertThrowsError(try URLNormalizer.normalize("https://watch.example.com/subpath")) { error in
            XCTAssertEqual(error as? URLNormalizationError, .nonRootPathNotAllowed)
        }
        XCTAssertThrowsError(try URLNormalizer.normalize("https://watch.example.com/?foo=bar")) { error in
            XCTAssertEqual(error as? URLNormalizationError, .queryOrFragmentNotAllowed)
        }
        XCTAssertThrowsError(try URLNormalizer.normalize("https://watch.example.com/#section")) { error in
            XCTAssertEqual(error as? URLNormalizationError, .queryOrFragmentNotAllowed)
        }
    }

    func testResolvedOriginExtractsFinalRedirectedOrigin() throws {
        let redirected = try XCTUnwrap(URL(string: "https://watch.example.com:443/api/info"))
        XCTAssertEqual(try URLNormalizer.resolvedOrigin(from: redirected), "https://watch.example.com")

        let customPort = try XCTUnwrap(URL(string: "http://100.64.0.2:8080/api/info"))
        XCTAssertEqual(try URLNormalizer.resolvedOrigin(from: customPort), "http://100.64.0.2:8080")
    }

    func testLocalNetworkHostDetection() {
        XCTAssertTrue(URLNormalizer.isLocalNetworkHost("192.168.1.42"))
        XCTAssertTrue(URLNormalizer.isLocalNetworkHost("10.0.0.5"))
        XCTAssertTrue(URLNormalizer.isLocalNetworkHost("172.16.4.1"))
        XCTAssertTrue(URLNormalizer.isLocalNetworkHost("unraid.local"))
        XCTAssertTrue(URLNormalizer.isLocalNetworkHost("[fd00::1]"))
        XCTAssertTrue(URLNormalizer.isLocalNetworkHost("fc00::dead:beef"))
        XCTAssertTrue(URLNormalizer.isLocalNetworkHost("fe80::1"))
        XCTAssertFalse(URLNormalizer.isLocalNetworkHost("172.32.0.1"))
        XCTAssertFalse(URLNormalizer.isLocalNetworkHost("watch.example.com"))
        XCTAssertFalse(URLNormalizer.isLocalNetworkHost("fc.example.com"))
        XCTAssertFalse(URLNormalizer.isLocalNetworkHost("fd00.example.org"))
        XCTAssertFalse(URLNormalizer.isLocalNetworkHost("fe80.example.com"))
    }
}
