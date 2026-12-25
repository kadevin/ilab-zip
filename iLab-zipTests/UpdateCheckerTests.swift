import XCTest
@testable import iLab_zip

final class UpdateCheckerTests: XCTestCase {

    func testVersionComparisonHandlesNumericSegmentsAndPrefixes() {
        XCTAssertTrue(UpdateChecker.isNewer("1.1.2", than: "1.1.1"))
        XCTAssertTrue(UpdateChecker.isNewer("v1.1.10", than: "1.1.2"))
        XCTAssertTrue(UpdateChecker.isNewer("2.0.0", than: "1.99.99"))
        XCTAssertTrue(UpdateChecker.isNewer("v1.2.0-beta.1", than: "1.1.1"))
        XCTAssertFalse(UpdateChecker.isNewer("1.1.1", than: "1.1.1"))
        XCTAssertFalse(UpdateChecker.isNewer("v1.1.0", than: "1.1.1"))
        XCTAssertFalse(UpdateChecker.isNewer("1.1", than: "1.1.0"))
    }

    func testMatchingAssetSelectsCurrentArchitectureDMG() throws {
        let json = """
        {
          "tag_name": "v1.2.0",
          "draft": false,
          "prerelease": false,
          "html_url": "https://github.com/kadevin/ilab-zip/releases/tag/v1.2.0",
          "assets": [
            {
              "name": "iLab-zip-v1.2.0-arm64.dmg",
              "browser_download_url": "https://github.com/kadevin/ilab-zip/releases/download/v1.2.0/iLab-zip-v1.2.0-arm64.dmg"
            },
            {
              "name": "iLab-zip-v1.2.0-x86_64.dmg",
              "browser_download_url": "https://github.com/kadevin/ilab-zip/releases/download/v1.2.0/iLab-zip-v1.2.0-x86_64.dmg"
            }
          ]
        }
        """.data(using: .utf8)!

        let release = try JSONDecoder().decode(UpdateChecker.GitHubRelease.self, from: json)

        XCTAssertEqual(UpdateChecker.matchingAsset(in: release, arch: "arm64")?.name, "iLab-zip-v1.2.0-arm64.dmg")
        XCTAssertEqual(UpdateChecker.matchingAsset(in: release, arch: "x86_64")?.name, "iLab-zip-v1.2.0-x86_64.dmg")
        XCTAssertNil(UpdateChecker.matchingAsset(in: release, arch: "universal"))
    }
}
