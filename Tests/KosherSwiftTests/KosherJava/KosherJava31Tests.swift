//
//  KosherJava31Tests.swift
//  KosherSwiftTests
//
//  Cases for what KosherJava 3.0.0 and 3.1.0 added or fixed, from its AstronomicalCalendarTest.java,
//  SpecialDayZmanimTest.java and UT_YerushalmiTest.java. The horizon elevation, chatzos setting and candle lighting
//  cases have no KosherJava counterpart.
//

import XCTest
@testable import KosherSwift

final class KosherJava31Tests: XCTestCase {
    private func zone(hours: Int) -> TimeZone { TimeZone(secondsFromGMT: hours * 3600)! }

    /// A result on the wrong day is 24 hours off.
    private func assertEventNear(_ label: String, _ lat: Double, _ lng: Double, _ zoneHours: Int, _ day: (Int, Int, Int),
                                 _ event: (AstronomicalCalendar) -> Date?, _ expectedMillis: Int64, line: UInt = #line) {
        let timezone = zone(hours: zoneHours)
        let location = GeoLocation(lat: lat, lng: lng, timezone: timezone, elevation: 0, name: label)
        let calendar = AstronomicalCalendar(location: location, date: TestLocations.date(day.0, day.1, day.2, in: timezone))
        guard let actual = event(calendar) else { return XCTFail("\(label): nil", line: line) }
        XCTAssertEqual(actual.timeIntervalSince1970, Double(expectedMillis) / 1000, accuracy: 1, label, line: line)
    }

    func testEventsFallOnTheirOwnDate() {
        assertEventNear("sunrise after 18:00", -70, 35.235, 2, (2021, 1, 25), { $0.seaLevelSunrise }, 1611527037358)
        assertEventNear("sunset before 06:00", -70, -179.37, -12, (2021, 1, 23), { $0.seaLevelSunset }, 1611488915349)
        assertEventNear("sunset after 30:00", 68.88, 179, 12, (2021, 12, 2), { $0.seaLevelSunset }, 1638403159563)
        assertEventNear("midnight before 12:00", -70, -179.37, -12, (2021, 1, 1), { $0.getSolarMidnight() }, 1609588897446)
        assertEventNear("noon before 00:00", -70, -179.37, -12, (2021, 1, 1), { $0.getSunTransit() }, 1609545683526)
        assertEventNear("noon after 24:00", -70, 179, 12, (2021, 9, 14), { $0.getSunTransit() }, 1631577581205)
    }

    /// Cape Schmidt, Chukotka, where the sun is up for about ten minutes around noon on 10 January 2021.
    func testPolarSunriseNearTheDateLineIsOnItsOwnDate() {
        let anadyr = TimeZone(identifier: "Asia/Anadyr")!
        var local = Calendar(identifier: .gregorian)
        local.timeZone = anadyr
        let location = GeoLocation(lat: 68.88, lng: -179.37, timezone: anadyr, elevation: 0, name: "Cape Schmidt")
        let calculators: [any AstronomicalCalculator] = [NOAACalculator(), MeeusCalculator(), SPACalculator()]
        for calculator in calculators {
            let calendar = AstronomicalCalendar(location: location, date: TestLocations.date(2021, 1, 10, in: anadyr), astronomicalCalculator: calculator)
            guard let sunrise = calendar.seaLevelSunrise, let sunset = calendar.seaLevelSunset else {
                XCTFail("\("\(type(of: calculator))"): no sunrise or sunset")
                continue
            }
            XCTAssertEqual(local.component(.day, from: sunrise), 10, "\(type(of: calculator))")
            XCTAssertLessThan(sunrise, sunset, "\(type(of: calculator))")
        }
    }

    func testPolarZmanimDuringPolarDay() {
        let oslo = TimeZone(identifier: "Europe/Oslo")!
        let calendar = ComplexZmanimCalendar(location: TestLocations.norway(oslo), date: TestLocations.date(2017, 6, 21, in: oslo))
        XCTAssertNil(calendar.sunrise)
        XCTAssertNil(calendar.sunset)
        assertInstant(calendar.polarSunriseBenIshChai(), "2017-06-21T06:01:13.021342105Z", "polarSunriseBenIshChai")
        assertInstant(calendar.polarSunsetBenIshChai(), "2017-06-21T16:49:17.587975180Z", "polarSunsetBenIshChai")
        assertInstant(calendar.polarPlagHaminchaBenIshChai(), "2017-06-21T15:41:47.112284232Z", "polarPlagBenIshChai")
        assertInstant(calendar.polarStartOfDayTeshuvosVehanhagos(), "2017-06-21T23:25:21.765329979Z", "polarStartOfDayTeshuvos")
        assertInstant(calendar.polarPlagHaminchaTeshuvosVehanhagos(), "2017-06-21T20:55:21.765329979Z", "polarPlagTeshuvos")
    }

    private func assertDaf(_ year: Int, _ month: Int, _ day: Int, _ masechta: Int, _ daf: Int, line: UInt = #line) {
        let result = DafYomiCalculator.getDafYomiYerushalmi(cal: JewishCalendar(date: TestLocations.localDate(year, month, day)))
        XCTAssertEqual(result?.masechtaNumber, masechta, "\(year)-\(month)-\(day)", line: line)
        XCTAssertEqual(result?.daf, daf, "\(year)-\(month)-\(day)", line: line)
    }

    /// Cycles lengthened by a Tisha B'Av near their end still have every daf, ending with Niddah 13.
    func testYerushalmiCyclesAroundTishaBav() {
        assertDaf(2172, 8, 6, 38, 12)
        assertDaf(2172, 8, 7, 38, 13)
        assertDaf(2172, 8, 8, 0, 1)
        assertDaf(2480, 8, 14, 38, 12)
        XCTAssertNil(DafYomiCalculator.getDafYomiYerushalmi(cal: JewishCalendar(date: TestLocations.localDate(2480, 8, 15))))
        assertDaf(2480, 8, 16, 38, 13)
        assertDaf(2480, 8, 17, 0, 1)
    }

    func testHorizonElevationMovesOnlyItsOwnSide() {
        let date = TestLocations.date(2017, 10, 17)
        func calendar(rise: Double, set: Double) -> ZmanimCalendar {
            let location = GeoLocation(lat: 40.0721087, lng: -74.2400243, timezone: TestLocations.newYork, elevation: 500, name: "Lakewood",
                                       horizonElevationAtSunrise: rise, horizonElevationAtSunset: set)
            return ZmanimCalendar(location: location, date: date, shouldUseElevation: true)
        }
        let flat = calendar(rise: 0, set: 0)
        let mountainInTheEast = calendar(rise: 500, set: 0)
        XCTAssertGreaterThan(mountainInTheEast.sunrise!, flat.sunrise!)
        XCTAssertEqual(mountainInTheEast.sunset, flat.sunset)
        XCTAssertEqual(mountainInTheEast.sunrise!.timeIntervalSince(mountainInTheEast.seaLevelSunrise!), 0, accuracy: 0.001)
    }

    func testChatzosSettings() {
        let calendar = ZmanimCalendar(location: TestLocations.lakewood(), date: TestLocations.date(2017, 10, 17))
        XCTAssertEqual(calendar.chatzos(), calendar.getSunTransit())
        XCTAssertEqual(calendar.chatzosHalayla(), calendar.getSolarMidnight())
        calendar.useAstronomicalChatzos = false
        XCTAssertEqual(calendar.chatzos(), calendar.chatzosAsHalfDay())
        XCTAssertNotEqual(calendar.chatzosHalayla(), calendar.getSolarMidnight())
    }

    /// On a short enough winter day 18 minutes before sunset is before *plag hamincha*.
    func testCandleLightingBeforePlagIsNil() {
        let oslo = TimeZone(identifier: "Europe/Oslo")!
        let tromso = GeoLocation(lat: 69.6492, lng: 18.9553, timezone: oslo, elevation: 0, name: "Tromso")
        let calendar = ZmanimCalendar(location: tromso, date: TestLocations.date(2025, 11, 25, in: oslo))
        XCTAssertNotNil(calendar.seaLevelSunset)
        XCTAssertNil(calendar.getCandleLighting())
    }
}
