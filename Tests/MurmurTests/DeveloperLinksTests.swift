import XCTest
@testable import Murmur

final class DeveloperLinksTests: XCTestCase {
    func testLinksPointAtTheDeveloperAndWebsite() {
        XCTAssertEqual(DeveloperLinks.developer.absoluteString, "https://macupgraded.com/developer.html")
        XCTAssertEqual(DeveloperLinks.website.absoluteString, "https://macupgraded.com/murmur/")
        XCTAssertEqual(DeveloperLinks.contact.absoluteString, "https://macupgraded.com/index.html?app=Murmur#contact")
        XCTAssertEqual(DeveloperLinks.tip.absoluteString, "https://macupgraded.com/#support")
    }
}
