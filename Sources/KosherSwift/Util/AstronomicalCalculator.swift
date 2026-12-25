//
//  AstronomicalCalculator.swift
//  YidKitiOS
//
//  Created by Daniel Smith on 12/19/23.
//

import Foundation

/// An abstract class that all sun time calculating classes extend. This allows the algorithm used to be changed at
/// runtime, easily allowing comparison the results of using different algorithms.
///
/// - ToDo: Consider methods that would allow atmospheric modeling. This can currently be adjusted by setting the
///   refraction.
public protocol AstronomicalCalculator {
    /// A method that calculates UTC sunrise as well as any time based on an angle above or below sunrise. This abstract
    /// method is implemented by the classes that extend this class.
    ///
    /// - Parameters:
    ///   - date: Used to calculate day of year.
    ///   - location: The location information used for astronomical calculating sun times.
    ///   - zenith: the azimuth below the vertical zenith of 90 degrees. for sunrise typically the zenith used for the
    ///     calculation uses geometric zenith of 90° and adjusts this slightly to account for solar refraction
    ///     and the sun's radius. Another example would be `nauticalTwilightStart` that passes `Zenith.nautical`
    ///     to this method.
    ///   - adjustForElevation: Should the time be adjusted for elevation
    /// - Returns: The UTC time of sunrise in 24 hour format. 5:45:00 AM will return 5.75.0. If an error was encountered
    ///   in the calculation (expected behavior for some locations such as near the poles, `Double.nan` will be
    ///   returned.
    /// - SeeAlso: `getElevationAdjustment()`
    func getUtcSunrise(date: Date, location: GeoLocation, zenith: Double, adjustForElevation: Bool) -> Double

    /// A method that calculates UTC sunset as well as any time based on an angle above or below sunset. This abstract
    /// method is implemented by the classes that extend this class.
    ///
    /// - Parameters:
    ///   - date: Used to calculate day of year.
    ///   - location: The location information used for astronomical calculating sun times.
    ///   - zenith: the azimuth below the vertical zenith of 90°. For sunset typically the zenith used for the
    ///     calculation uses geometric zenith of 90° and adjusts this slightly to account for solar refraction
    ///     and the sun's radius. Another example would be `nauticalTwilightEnd` that passes `Zenith.nautical`
    ///     to this method.
    ///   - adjustForElevation: Should the time be adjusted for elevation
    /// - Returns: The UTC time of sunset in 24 hour format. 5:45:00 AM will return 5.75.0. If an error was encountered
    ///   in the calculation (expected behavior for some locations such as near the poles, `Double.nan` will be
    ///   returned.
    /// - SeeAlso: `getElevationAdjustment()`
    func getUtcSunset(date: Date, location: GeoLocation, zenith: Double, adjustForElevation: Bool) -> Double
    
    init()

	/// Return [solar noon](https://en.wikipedia.org/wiki/Noon#Solar_noon) (UTC) for the given day at the given location
	/// on earth. The the `NOAACalculator` implementation calculates true solar noon, while the `SunTimesCalculator`
	/// approximates it, calculating the time as halfway between sunrise and sunset.
	///
	/// - Parameters:
	///   - date: Used to calculate day of year.
	///   - geoLocation: The location information used for astronomical calculating sun times.
	/// - Returns: the time in minutes from zero UTC
	func getUTCNoon(date: Date, geoLocation: GeoLocation) -> Double

    /// UTC time in hours of solar midnight (the sun's lower transit) following noon on the date.
    func getUTCMidnight(date: Date, geoLocation: GeoLocation) -> Double

    /// The sun's elevation in degrees at an instant, or NaN if the calculator doesn't support it.
    func getSolarElevation(instant: Date, geoLocation: GeoLocation) -> Double

    /// The sun's azimuth in degrees east of north at an instant, or NaN if the calculator doesn't support it.
    func getSolarAzimuth(instant: Date, geoLocation: GeoLocation) -> Double

    /// UTC time in hours when the sun is due east (90) or west (270), or NaN if it never is or the calculator doesn't
    /// support it.
    func getTimeAtAzimuth(date: Date, geoLocation: GeoLocation, azimuth: Double) -> Double
}

extension AstronomicalCalculator {
    public func getUTCMidnight(date: Date, geoLocation: GeoLocation) -> Double {
        (getUTCNoon(date: date, geoLocation: geoLocation) + 12).truncatingRemainder(dividingBy: 24)
    }

    public func getSolarElevation(instant: Date, geoLocation: GeoLocation) -> Double { .nan }

    public func getSolarAzimuth(instant: Date, geoLocation: GeoLocation) -> Double { .nan }

    public func getTimeAtAzimuth(date: Date, geoLocation: GeoLocation, azimuth: Double) -> Double { .nan }
}
