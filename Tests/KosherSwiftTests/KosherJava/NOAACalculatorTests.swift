//
//  NOAACalculatorTests.swift
//  KosherSwiftTests
//
//  Port of KosherJava 3.1.0's util/NOAACalculatorTest.java. Results are UTC hours, asserted to the same 1e-8 hours.
//  getTimeAtAzimuthRejectsUnsupportedAzimuth isn't ported: Swift traps on the precondition instead of throwing.
//

import XCTest
@testable import KosherSwift

final class NOAACalculatorTests: XCTestCase {
    private let zenith = 90.0 // AstronomicalCalculator.GEOMETRIC_ZENITH
    private let noEvent = Double.nan
    private let delta = 1e-8 // KosherJava's DELTA, in hours
    private func calculator() -> NOAACalculator { NOAACalculator() }

    private func geo(_ location: String) -> GeoLocation {
        switch location {
        case "NJ": return TestLocations.nj(TestLocations.utc)
        case "LA": return TestLocations.la(TestLocations.utc)
        case "JERUSALEM": return TestLocations.jerusalem(TestLocations.utc)
        case "NORWAY": return TestLocations.norway(TestLocations.utc)
        case "SYDNEY": return TestLocations.sydney(TestLocations.utc)
        case "MACAPA": return TestLocations.macapa(TestLocations.utc)
        case "SUVA": return TestLocations.suva(TestLocations.utc)
        case "USHUAIA": return TestLocations.ushuaia(TestLocations.utc)
        default: fatalError("Unknown location: \(location)")
        }
    }

    private func date(_ iso: String) -> Date {
        let parts = iso.split(separator: "-").map { Int($0)! }
        return TestLocations.date(parts[0], parts[1], parts[2], in: TestLocations.utc)
    }

    /// KosherJava's `LocalDateTime.parse("yyyy-MM-dd HH:mm:ss").toInstant(ZoneOffset.UTC)`.
    private func instant(_ dateTime: String) -> Date {
        TestLocations.instant(dateTime.replacingOccurrences(of: " ", with: "T") + "Z")
    }

    private func assertUtcHour(_ label: String, _ expected: Double, _ actual: Double, line: UInt = #line) {
        if expected.isNaN {
            XCTAssertTrue(actual.isNaN, "\(label) should have no event (NaN)", line: line)
        } else {
            XCTAssertEqual(actual, expected, accuracy: delta, label, line: line)
        }
    }

    func testGetUTCSunrise() {
        let cases: [(String, String, String, Double)] = [
            ("NJ Standard Date", "2017-10-17", "NJ", 11.13540831),
            ("LA Standard Date", "2017-10-17", "LA", 14.00704301),
            ("Jerusalem Hist. Date", "1955-02-26", "JERUSALEM", 4.11872483),
            ("Norway Polar Solstice", "2017-06-21", "NORWAY", noEvent),
            ("Sydney Leap Day", "2020-02-29", "SYDNEY", 19.68246214),
            ("Macapa Equator New Year", "2000-01-01", "MACAPA", 9.39008078),
            ("Suva Fiji Solstice", "2023-06-21", "SUVA", 18.60488873),
            ("Ushuaia Southern Winter", "2017-06-21", "USHUAIA", 12.95743787),
            ("NJ Future DeltaT", "2100-07-04", "NJ", 9.44903860),
        ]
        for (label, day, location, expected) in cases {
            assertUtcHour(label, expected, NOAACalculator().getUtcSunrise(date: date(day), location: geo(location), zenith: zenith, adjustForElevation: true))
        }
    }

    func testGetUTCSunset() {
        let cases: [(String, String, String, Double)] = [
            ("NJ Standard Date", "2017-10-17", "NJ", 22.24081501),
            ("LA Standard Date", "2017-10-17", "LA", 1.31823827),
            ("Jerusalem Hist. Date", "1955-02-26", "JERUSALEM", 15.64544001),
            ("Norway Polar Solstice", "2017-06-21", "NORWAY", noEvent),
            ("Sydney Leap Day", "2020-02-29", "SYDNEY", 8.56373515),
            ("Macapa Equator New Year", "2000-01-01", "MACAPA", 21.53146217),
            ("Suva Fiji Solstice", "2023-06-21", "SUVA", 5.65781259),
            ("Ushuaia Southern Winter", "2017-06-21", "USHUAIA", 20.21256620),
            ("NJ Future DeltaT", "2100-07-04", "NJ", 0.58065990),
        ]
        for (label, day, location, expected) in cases {
            assertUtcHour(label, expected, NOAACalculator().getUtcSunset(date: date(day), location: geo(location), zenith: zenith, adjustForElevation: true))
        }
    }

    func testGetUTCNoon() {
        let cases: [(String, String, String, Double)] = [
            ("NJ Standard Date", "2017-10-17", "NJ", 16.69315478),
            ("LA Standard Date", "2017-10-17", "LA", 19.66659743),
            ("Jerusalem Hist. Date", "1955-02-26", "JERUSALEM", 9.87832210),
            ("Norway Polar Solstice", "2017-06-21", "NORWAY", 11.42090460),
            ("Sydney Leap Day", "2020-02-29", "SYDNEY", 2.12779094),
            ("Macapa Equator New Year", "2000-01-01", "MACAPA", 15.46078241),
            ("Suva Fiji Solstice", "2023-06-21", "SUVA", 0.13137581),
            ("Ushuaia Southern Winter", "2017-06-21", "USHUAIA", 16.58492880),
            ("NJ Future DeltaT", "2100-07-04", "NJ", 17.01703523),
        ]
        for (label, day, location, expected) in cases {
            assertUtcHour(label, expected, NOAACalculator().getUTCNoon(date: date(day), geoLocation: geo(location)))
        }
    }

    func testGetUTCSunriseAtZenith() {
        let cases: [(String, String, String, Double, Double)] = [
            ("NJ Civil", "2017-10-17", "NJ", 96.0, 10.70891556),
            ("NJ Nautical", "2017-10-17", "NJ", 102.0, 10.17562194),
            ("NJ Astronomical", "2017-10-17", "NJ", 108.0, 9.64406486),
            ("Sydney Civil", "2020-02-29", "SYDNEY", 96.0, 19.27827196),
        ]
        for (label, day, location, zenith, expected) in cases {
            assertUtcHour(label, expected, NOAACalculator().getUtcSunrise(date: date(day), location: geo(location), zenith: zenith, adjustForElevation: true))
        }
    }

    func testGetUTCSunriseWithoutElevationAdjustment() {
        let cases: [(String, String, String, Double)] = [
            ("NJ No Elev Adj", "2017-10-17", "NJ", 11.17291440),
            ("Jerusalem No Elev Adj", "1955-02-26", "JERUSALEM", 4.18884065),
        ]
        for (label, day, location, expected) in cases {
            assertUtcHour(label, expected, NOAACalculator().getUtcSunrise(date: date(day), location: geo(location), zenith: zenith, adjustForElevation: false))
        }
    }

    func testGetUTCMidnight() {
        let cases: [(String, String, String, Double)] = [
            ("NJ Standard Date", "2017-10-17", "NJ", 4.69150247),
            ("LA Standard Date", "2017-10-17", "LA", 7.66495567),
            ("Jerusalem Hist. Date", "1955-02-26", "JERUSALEM", 21.87692914),
            ("Norway Polar Solstice", "2017-06-21", "NORWAY", 23.42271259),
            ("Sydney Leap Day", "2020-02-29", "SYDNEY", 14.12619634),
            ("Macapa Equator New Year", "2000-01-01", "MACAPA", 3.46470789),
            ("Suva Fiji Solstice", "2023-06-21", "SUVA", 12.13318970),
            ("Ushuaia Southern Winter", "2017-06-21", "USHUAIA", 4.58673539),
            ("NJ Future DeltaT", "2100-07-04", "NJ", 5.01848806),
        ]
        for (label, day, location, expected) in cases {
            assertUtcHour(label, expected, calculator().getUTCMidnight(date: date(day), geoLocation: geo(location)))
        }
    }

    func testGetTimeAtAzimuth() {
        let cases: [(String, String, String, Double, Double)] = [
            ("NJ East", "2017-10-17", "NJ", 90.0, 9.96599151),
            ("NJ West", "2017-10-17", "NJ", 270.0, 23.43667951),
            ("LA East", "2017-10-17", "LA", 90.0, 12.71769344),
            ("LA West", "2017-10-17", "LA", 270.0, 2.63764230),
            ("Sydney East", "2020-02-29", "SYDNEY", 90.0, 20.92605878),
            ("Sydney West", "2020-02-29", "SYDNEY", 270.0, 7.34651923),
            ("Macapa East No Cross", "2000-01-01", "MACAPA", 90.0, noEvent),
            ("Polar East", "2017-06-21", "NORWAY", 90.0, 6.02028371),
        ]
        for (label, day, location, azimuth, expected) in cases {
            assertUtcHour(label, expected, calculator().getTimeAtAzimuth(date: date(day), geoLocation: geo(location), azimuth: azimuth))
        }
    }

    func testGetSolarElevation() {
        let cases: [(String, String, String, Double)] = [
            ("NJ Noon", "2017-10-17 12:00:00", "NJ", 8.24496867),
            ("NJ Evening", "2017-10-17 18:30:00", "NJ", 33.56992906),
            ("LA Evening", "2017-10-17 20:00:00", "LA", 46.19384884),
            ("Polar Midnight", "2017-06-21 00:00:00", "NORWAY", 3.98724677),
            ("Sydney Morning", "2020-02-29 20:00:00", "SYDNEY", 2.89748529),
            ("Macapa Local Noon", "2000-01-01 15:00:00", "MACAPA", 65.99072692),
            ("Suva Afternoon", "2023-06-21 02:00:00", "SUVA", 40.24513182),
        ]
        for (label, time, location, expected) in cases {
            XCTAssertEqual(calculator().getSolarElevation(instant: instant(time), geoLocation: geo(location)), expected, accuracy: delta, label)
        }
    }

    func testGetSolarAzimuth() {
        let cases: [(String, String, String, Double)] = [
            ("NJ Noon", "2017-10-17 12:00:00", "NJ", 110.14145579),
            ("NJ Evening", "2017-10-17 18:30:00", "NJ", 212.62717267),
            ("LA Evening", "2017-10-17 20:00:00", "LA", 187.13298966),
            ("Polar Midnight", "2017-06-21 00:00:00", "NORWAY", 8.00635444),
            ("Sydney Morning", "2020-02-29 20:00:00", "SYDNEY", 97.32262775),
            ("Macapa Local Noon", "2000-01-01 15:00:00", "MACAPA", 164.21440268),
            ("Suva Afternoon", "2023-06-21 02:00:00", "SUVA", 325.62368833),
        ]
        for (label, time, location, expected) in cases {
            XCTAssertEqual(calculator().getSolarAzimuth(instant: instant(time), geoLocation: geo(location)), expected, accuracy: delta, label)
        }
    }

    func testGetCalculatorName() {
        XCTAssertEqual(calculator().calculatorName, "US National Oceanic and Atmospheric Administration Algorithm")
    }

    /// Days when the sun only just reaches the zenith, around midnight. With the declination at noon the zenith looks out
    /// of reach, but with the declination at solar midnight it is reached.
    func testGetUTCSunRiseSetWhenOnlyJustReached() {
        let london = GeoLocation(lat: 51.5074, lng: -0.1278, timezone: TestLocations.utc, elevation: 0, name: "London")
        let arctic = GeoLocation(lat: 75.51550698948259, lng: -0.9961193842273985, timezone: TestLocations.utc, elevation: 1516.0617032522935, name: "Arctic")
        let cases: [(String, GeoLocation, String, Double, Bool, Double)] = [
            ("London 16.1° alos, sun just reaches it", london, "2024-06-03", 106.1, true, 0.17183556),
            ("London 18° tzais, sun just reaches it", london, "2024-07-20", 108.0, false, 23.85934340),
            ("75.5°N sunrise just after midnight", arctic, "2093-04-22", zenith, true, 0.21591651),
        ]
        for (label, location, day, angle, isSunrise, expected) in cases {
            let actual = isSunrise
                ? calculator().getUtcSunrise(date: date(day), location: location, zenith: angle, adjustForElevation: angle == zenith)
                : calculator().getUtcSunset(date: date(day), location: location, zenith: angle, adjustForElevation: angle == zenith)
            assertUtcHour(label, expected, actual)
        }
    }
}
