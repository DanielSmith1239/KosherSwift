//
//  NOAACalculator.swift
//  YidKitiOS
//
//  Created by Daniel Smith on 12/19/23.
//

import Foundation

/// The US [National Oceanic and Atmospheric Administration](https://www.noaa.gov) algorithm, based on Jean Meeus's
/// *Astronomical Algorithms*. This is the default calculator. Ported from KosherJava 3.1.0.
public final class NOAACalculator: HorizonAdjustingCalculator, AstronomicalCalculator {
    public var calculatorName: String { "US National Oceanic and Atmospheric Administration Algorithm" }

    private static let julianDayJan12000 = 2451545.0
    private static let julianDaysPerCentury = 36525.0

    public required init() { super.init() }

    public func getUtcSunrise(date: Date, location: GeoLocation, zenith: Double, adjustForElevation: Bool) -> Double {
        getUTCSunRiseSet(date, location, zenith, adjustForElevation, .sunrise)
    }

    public func getUtcSunset(date: Date, location: GeoLocation, zenith: Double, adjustForElevation: Bool) -> Double {
        getUTCSunRiseSet(date, location, zenith, adjustForElevation, .sunset)
    }

    public func getUTCNoon(date: Date, geoLocation: GeoLocation) -> Double {
        let julianDay = Self.julianDay(date, geoLocation)
        return cached(julianDay, ResultKey(geoLocation, .noon)) {
            Self.normalizeHours(Self.getSolarNoonMidnightUTC(julianDay, -geoLocation.lng, .noon) / 60)
        }
    }

    public func getUTCMidnight(date: Date, geoLocation: GeoLocation) -> Double {
        let julianDay = Self.julianDay(date, geoLocation)
        return cached(julianDay, ResultKey(geoLocation, .midnight)) {
            Self.normalizeHours(Self.getSolarNoonMidnightUTC(julianDay, -geoLocation.lng, .midnight) / 60)
        }
    }

    private func getUTCSunRiseSet(_ date: Date, _ location: GeoLocation, _ zenith: Double, _ adjustForElevation: Bool, _ solarEvent: SolarEvent) -> Double {
        let julianDay = Self.julianDay(date, location)
        return cached(julianDay, ResultKey(location, solarEvent, zenith: zenith, adjustForElevation: adjustForElevation)) {
            let localDate = Self.localDate(date, location)
            let elevation = elevation(for: solarEvent, at: location, adjust: adjustForElevation)
            let adjustedZenith = adjustZenith(zenith, elevation: elevation, year: localDate.year, month: localDate.month, day: localDate.day)
            let riseSet = Self.getSunRiseSetUTC(julianDay, location.lat, -location.lng, adjustedZenith, solarEvent)
            return Self.normalizeHours(riseSet / 60)
        }
    }

    public func getSolarElevation(instant: Date, geoLocation: GeoLocation) -> Double {
        Self.getSolarElevationAzimuth(instant, geoLocation, isAzimuth: false)
    }

    public func getSolarAzimuth(instant: Date, geoLocation: GeoLocation) -> Double {
        Self.getSolarElevationAzimuth(instant, geoLocation, isAzimuth: true)
    }

    public func getTimeAtAzimuth(date: Date, geoLocation: GeoLocation, azimuth targetAzimuth: Double) -> Double {
        precondition(targetAzimuth == 90.0 || targetAzimuth == 270.0, "The targetAzimuth must be 90 or 270. Other azimuth values are not supported")
        let julianDay = Self.julianDay(date, geoLocation)
        let solarNoonBase = 0.5 - (geoLocation.lng / 360.0)
        var dateTime = solarNoonBase + (targetAzimuth == 90.0 ? 0.25 : 0.75)
        for _ in 0..<3 {
            let julianCenturies = Self.getJulianCenturiesFromJulianDay(julianDay + dateTime)
            let ratio = tanDegrees(Self.getSunDeclination(julianCenturies)) / tanDegrees(geoLocation.lat)
            if ratio.isNaN || ratio > 1.0 || ratio < -1.0 { // the tropics, the poles and the equator
                return .nan
            }
            let offset = (targetAzimuth == 90.0 ? -1.0 : 1.0) * (acosDegrees(ratio) / 360.0)
            dateTime = solarNoonBase + offset - (Self.getEquationOfTime(julianCenturies) / 1440.0)
        }
        return Self.normalizeHours(dateTime * 24.0)
    }

    private static func getJulianCenturiesFromJulianDay(_ julianDay: Double) -> Double {
        (julianDay - julianDayJan12000) / julianDaysPerCentury
    }

    private static func getSunGeometricMeanLongitude(_ julianCenturies: Double) -> Double {
        normalizeDegrees(280.46646 + julianCenturies * (36000.76983 + 0.0003032 * julianCenturies))
    }

    private static func getSunGeometricMeanAnomaly(_ julianCenturies: Double) -> Double {
        357.52911 + julianCenturies * (35999.05029 - 0.0001537 * julianCenturies)
    }

    private static func getEarthOrbitEccentricity(_ julianCenturies: Double) -> Double {
        0.016708634 - julianCenturies * (0.000042037 + 0.0000001267 * julianCenturies)
    }

    private static func getSunEquationOfCenter(_ julianCenturies: Double) -> Double {
        let m = getSunGeometricMeanAnomaly(julianCenturies)
        let sinm = sinDegrees(m)
        let sin2m = sinDegrees(m + m)
        let sin3m = sinDegrees(m + m + m)
        return sinm * (1.914602 - julianCenturies * (0.004817 + 0.000014 * julianCenturies))
            + sin2m * (0.019993 - 0.000101 * julianCenturies)
            + sin3m * 0.000289
    }

    private static func getSunApparentLongitude(_ julianCenturies: Double) -> Double {
        let sunTrueLongitude = getSunGeometricMeanLongitude(julianCenturies) + getSunEquationOfCenter(julianCenturies)
        let omega = 125.04 - 1934.136 * julianCenturies
        return sunTrueLongitude - 0.00569 - 0.00478 * sinDegrees(omega)
    }

    private static func getMeanObliquityOfEcliptic(_ julianCenturies: Double) -> Double {
        let seconds = 21.448 - julianCenturies * (46.8150 + julianCenturies * (0.00059 - julianCenturies * (0.001813)))
        return 23.0 + (26.0 + (seconds / 60.0)) / 60.0
    }

    private static func getObliquityCorrection(_ julianCenturies: Double) -> Double {
        let omega = 125.04 - 1934.136 * julianCenturies
        return getMeanObliquityOfEcliptic(julianCenturies) + 0.00256 * cosDegrees(omega)
    }

    private static func getSunDeclination(_ julianCenturies: Double) -> Double {
        let sint = sinDegrees(getObliquityCorrection(julianCenturies)) * sinDegrees(getSunApparentLongitude(julianCenturies))
        return asinDegrees(sint)
    }

    private static func getEquationOfTime(_ julianCenturies: Double) -> Double {
        let epsilon = getObliquityCorrection(julianCenturies)
        let geomMeanLongSun = getSunGeometricMeanLongitude(julianCenturies)
        let eccentricityEarthOrbit = getEarthOrbitEccentricity(julianCenturies)
        let geomMeanAnomalySun = getSunGeometricMeanAnomaly(julianCenturies)
        var y = tanDegrees(epsilon / 2.0)
        y *= y
        let sin2l0 = sinDegrees(2.0 * geomMeanLongSun)
        let sinm = sinDegrees(geomMeanAnomalySun)
        let cos2l0 = cosDegrees(2.0 * geomMeanLongSun)
        let sin4l0 = sinDegrees(4.0 * geomMeanLongSun)
        let sin2m = sinDegrees(2.0 * geomMeanAnomalySun)
        var equationOfTime = y * sin2l0 - 2.0 * eccentricityEarthOrbit * sinm
        equationOfTime += 4.0 * eccentricityEarthOrbit * y * sinm * cos2l0
        equationOfTime -= 0.5 * y * y * sin4l0
        equationOfTime -= 1.25 * eccentricityEarthOrbit * eccentricityEarthOrbit * sin2m
        return toDegrees(equationOfTime) * 4.0 // in minutes of time
    }

    private static func getSunHourAngle(_ latitude: Double, _ solarDeclination: Double, _ zenith: Double, _ solarEvent: SolarEvent) -> Double {
        let ratio = cosDegrees(zenith) / (cosDegrees(latitude) * cosDegrees(solarDeclination))
            - tanDegrees(latitude) * tanDegrees(solarDeclination)
        let hourAngle = acos(ratio) // NaN when the sun never reaches this zenith
        return solarEvent == .sunset ? -hourAngle : hourAngle
    }

    private static func getSolarNoonMidnightUTC(_ julianDay: Double, _ longitude: Double, _ solarEvent: SolarEvent) -> Double {
        // First pass for approximate solar noon to calculate the equation of time
        let tnoon = getJulianCenturiesFromJulianDay(julianDay + longitude / 360.0)
        var equationOfTime = getEquationOfTime(tnoon)
        var solNoonUTC = (longitude * 4) - equationOfTime // minutes
        // Refine the equation of time at the calculated transit time
        for _ in 0..<2 {
            let newt = getJulianCenturiesFromJulianDay(julianDay + solNoonUTC / 1440.0)
            equationOfTime = getEquationOfTime(newt)
            solNoonUTC = (solarEvent == .noon ? 720 : 1440) + (longitude * 4) - equationOfTime
        }
        return solNoonUTC
    }

    private static func getSunRiseSetUTC(_ julianDay: Double, _ latitude: Double, _ longitude: Double, _ zenith: Double, _ solarEvent: SolarEvent) -> Double {
        let noonmin = getSolarNoonMidnightUTC(julianDay, longitude, .noon)
        let tnoon = getJulianCenturiesFromJulianDay(julianDay + noonmin / 1440.0)
        var equationOfTime = getEquationOfTime(tnoon)
        var solarDeclination = getSunDeclination(tnoon)
        var hourAngle = getSunHourAngle(latitude, solarDeclination, zenith, solarEvent)
        if hourAngle.isNaN {
            // Using the declination at noon, the sun never reaches this zenith today. The declination changes during the
            // day, so it may still just reach it around midnight: try again with the values at that solar midnight (the
            // one before sunrise, or after sunset) before reporting no event.
            let midnight = noonmin + (solarEvent == .sunrise ? -720 : 720)
            let tmidnight = getJulianCenturiesFromJulianDay(julianDay + midnight / 1440.0)
            equationOfTime = getEquationOfTime(tmidnight)
            solarDeclination = getSunDeclination(tmidnight)
            hourAngle = getSunHourAngle(latitude, solarDeclination, zenith, solarEvent)
        }
        var timeUTC = 720 + 4 * (longitude - toDegrees(hourAngle)) - equationOfTime
        // Second pass uses the fractional Julian day of the first result
        let newt = getJulianCenturiesFromJulianDay(julianDay + timeUTC / 1440.0)
        equationOfTime = getEquationOfTime(newt)
        solarDeclination = getSunDeclination(newt)
        hourAngle = getSunHourAngle(latitude, solarDeclination, zenith, solarEvent)
        timeUTC = 720 + 4 * (longitude - toDegrees(hourAngle)) - equationOfTime
        return timeUTC
    }

    private static func getSolarElevationAzimuth(_ instant: Date, _ geoLocation: GeoLocation, isAzimuth: Bool) -> Double {
        let lat = geoLocation.lat
        let lon = geoLocation.lng
        let (julianDay, fractionalDay) = julianDayAndFraction(instant)
        let jc = getJulianCenturiesFromJulianDay(julianDay + fractionalDay)
        let decl = getSunDeclination(jc)
        let eot = getEquationOfTime(jc)
        let trueSolarTime = ((fractionalDay + eot / 1440.0 + lon / 360.0) + 2).truncatingRemainder(dividingBy: 1)
        let hourAngle = trueSolarTime * 2 * Double.pi - Double.pi
        let cosZenith = sinDegrees(lat) * sinDegrees(decl) + cosDegrees(lat) * cosDegrees(decl) * cos(hourAngle)
        let zenithDeg = acosDegrees(max(-1, min(1, cosZenith)))
        let elevation = (90.0 - zenithDeg) + adjustElevationForRefraction(90.0 - zenithDeg)
        let azimuth: Double
        let azDenom = cosDegrees(lat) * sinDegrees(zenithDeg)
        if abs(azDenom) > 0.001 {
            let az = (sinDegrees(lat) * cosDegrees(zenithDeg) - sinDegrees(decl)) / azDenom
            azimuth = 180 - acosDegrees(max(-1, min(1, az))) * (hourAngle > 0 ? -1 : 1)
        } else {
            azimuth = lat > 0 ? 180 : 0
        }
        return isAzimuth ? (azimuth + 360).truncatingRemainder(dividingBy: 360) : elevation
    }

    private static func adjustElevationForRefraction(_ elevation: Double) -> Double {
        if elevation > 85.0 {
            return 0.0
        }
        let te = tanDegrees(elevation)
        let correction: Double
        if elevation > 5.0 {
            correction = 58.1 / te - 0.07 / pow(te, 3) + 0.000086 / pow(te, 5)
        } else if elevation > -0.575 {
            correction = 1735.0 + elevation * (-518.2 + elevation * (103.4 + elevation * (-12.79 + 0.711 * elevation)))
        } else {
            correction = -20.774 / te
        }
        return correction / 3600.0
    }
}
