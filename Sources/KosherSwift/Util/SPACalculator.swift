//
//  SPACalculator.swift
//  KosherSwift
//

import Foundation

/// Port of KosherJava 3.1.0's `SPACalculator`: NREL's Solar Position Algorithm (Reda & Andreas, NREL/TP-560-34302)
/// with the abridged VSOP87 series. Sunrise and sunset are solved against the topocentric (observer-based) position
/// of the sun, and refraction uses the configured ``pressure`` and ``temperature``.
public final class SPACalculator: HorizonAdjustingCalculator, AstronomicalCalculator {
    /// Returns the name of the algorithm.
    ///
    /// - Returns: the descriptive name of the algorithm.
    public var calculatorName: String { "NREL Solar Position Algorithm" }

    /// Whether to convert UT to Terrestrial Time with Delta T. KosherJava default: true.
    public var applyDeltaT = true {
        didSet { settingsChanged() }
    }
    /// A fixed Delta T in seconds to use instead of the estimate, or nil to estimate it.
    public var deltaTOverride: Double? = nil {
        didSet { settingsChanged() }
    }
    /// Atmospheric pressure in millibars, used for refraction of solar elevation. KosherJava default: 1013.25.
    public var pressure = 1013.25 {
        didSet { clearResultCache() }
    }
    /// Temperature in °C, used for refraction of solar elevation. KosherJava default: 10.
    public var temperature = 10.0 {
        didSet { clearResultCache() }
    }

    private static let julianDayJan12000 = 2451545.0
    private static let julianDaysPerCentury = 36525.0

    private static let interpolationNodes = 5
    private static let interpolationWindows = 4
    private static let guardMinSlope = 0.02
    private static let guardToleranceMinutes = 0.5 / 60000.0
    private static let maxZenithResidual = 1e-4
    private static let grazingMinSlope = 0.02
    private static let timeTolerance = 1.0 / 3600.0 / 1000.0
    private static let roundingError = 1e-8

    /// The values at solar noon that every zenith of a day shares.
    private struct NoonSolution {
        let julianDay: Double
        let lonWest: Double
        let declination: Double
        let equationOfTime: Double
    }

    /// The exact VSOP87 and nutation series at evenly spaced times across one day, to interpolate between.
    private struct SeriesWindow {
        let start: Double
        let nodes: [[Double]]
    }

    private let stateLock = NSLock()
    private var lastNoonSolution: NoonSolution?
    private var seriesWindows: [SeriesWindow] = []

    public required init() { super.init() }

    private func settingsChanged() {
        stateLock.lock()
        lastNoonSolution = nil
        seriesWindows = []
        stateLock.unlock()
        clearResultCache()
    }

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
    public func getUtcSunrise(date: Date, location: GeoLocation, zenith: Double, adjustForElevation: Bool) -> Double {
        getUTCSunRiseSet(date, location, zenith, adjustForElevation, .sunrise)
    }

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
    public func getUtcSunset(date: Date, location: GeoLocation, zenith: Double, adjustForElevation: Bool) -> Double {
        getUTCSunRiseSet(date, location, zenith, adjustForElevation, .sunset)
    }

    private func getUTCSunRiseSet(_ date: Date, _ location: GeoLocation, _ zenith: Double, _ adjustForElevation: Bool, _ solarEvent: SolarEvent) -> Double {
        let julianDay = Self.julianDay(date, location)
        return cached(julianDay, ResultKey(location, solarEvent, zenith: zenith, adjustForElevation: adjustForElevation)) {
            let localDate = Self.localDate(date, location)
            let elevation = elevation(for: solarEvent, at: location, adjust: adjustForElevation)
            let adjustedZenith = adjustZenith(zenith, elevation: elevation, year: localDate.year, month: localDate.month, day: localDate.day)
            let riseSet = solveRiseSet(julianDay, location, adjustedZenith, solarEvent)
            if riseSet.isNaN {
                return .nan
            }
            return Self.normalizeHours(riseSet / 60)
        }
    }

    private func noonSolution(_ jdDay: Double, _ lonWest: Double) -> NoonSolution {
        stateLock.lock()
        let last = lastNoonSolution
        stateLock.unlock()
        if let last, last.julianDay == jdDay, last.lonWest == lonWest {
            return last
        }
        let noonMin = solveNoonMidnight(jdDay, lonWest, .noon)
        let solution = NoonSolution(julianDay: jdDay, lonWest: lonWest,
                                    declination: solarCoords(jdDay + noonMin / 1440.0).delta,
                                    equationOfTime: equationOfTime(jdDay + noonMin / 1440.0))
        stateLock.lock()
        lastNoonSolution = solution
        stateLock.unlock()
        return solution
    }

    /// Minutes after 0:00 UTC of the date when the sun crosses the zenith, or NaN if it doesn't.
    private func solveRiseSet(_ jdDay: Double, _ location: GeoLocation, _ adjustedZenith: Double, _ solarEvent: SolarEvent) -> Double {
        let lonWest = -location.lng
        let lat = location.lat
        let lng = location.lng
        let elevation = location.elevation ?? 0

        // Closed-form first guess using the geocentric declination at local apparent noon
        let noon = noonSolution(jdDay, lonWest)
        let cosH0 = (cosDegrees(adjustedZenith) - sinDegrees(lat) * sinDegrees(noon.declination))
            / (cosDegrees(lat) * cosDegrees(noon.declination))
        if cosH0 < -1.0 || cosH0 > 1.0 {
            // the estimate says there is no event: let the exact search decide
            return bracketRiseSet(jdDay, lat, lng, elevation, adjustedZenith, solarEvent)
        }
        let h0 = acosDegrees(cosH0)
        let signed = solarEvent == .sunrise ? h0 : -h0
        let guess = 720 + 4 * (lonWest - signed) - noon.equationOfTime // minutes

        let window = Self.riseSetWindowMinutes(lng, solarEvent)
        func isInWindow(_ t: Double) -> Bool {
            solarEvent == .sunrise ? t > window.start && t <= window.end : t >= window.start && t < window.end
        }

        // Fast path: the secant on interpolated solar coordinates, accepted only after it is verified exactly
        let fast = secant(jdDay, lat, lng, elevation, adjustedZenith, guess)
        if isInWindow(fast.time)
            && isInterpolatedSolutionAcceptable(fast.time, fast.minSlope, fast.lastSlope, jdDay, lat, lng, elevation, adjustedZenith) {
            return fast.time
        }

        // Exact path: secant refinement on f(t) = topocentricTrueZenith(t) - adjustedZenith
        var t0 = guess
        var t1 = guess + 0.5
        var f0 = topocentricTrueZenith(jdDay + t0 / 1440.0, lat, lng, elevation) - adjustedZenith
        var f1 = topocentricTrueZenith(jdDay + t1 / 1440.0, lat, lng, elevation) - adjustedZenith
        var minSlope = abs((f1 - f0) / (t1 - t0)) // degrees per minute
        var i = 0
        while i < 12 && abs(f1) > 1e-9 {
            let denom = f1 - f0
            if denom == 0 {
                break
            }
            minSlope = min(minSlope, abs(denom / (t1 - t0)))
            let t2 = t1 - f1 * (t1 - t0) / denom
            t0 = t1
            f0 = f1
            t1 = t2
            f1 = topocentricTrueZenith(jdDay + t1 / 1440.0, lat, lng, elevation) - adjustedZenith
            i += 1
        }
        // Accept the secant result only if it converged onto the zenith inside this date's window, and no slow crossing
        // along the way suggests a near-grazing day. Otherwise the bracketing search decides.
        if isInWindow(t1) && abs(f1) <= Self.maxZenithResidual && minSlope >= Self.grazingMinSlope {
            return t1
        }
        return bracketRiseSet(jdDay, lat, lng, elevation, adjustedZenith, solarEvent)
    }

    private func isInterpolatedSolutionAcceptable(_ t: Double, _ minSlope: Double, _ lastSlope: Double, _ jdDay: Double, _ lat: Double, _ longitude: Double, _ elevation: Double, _ adjustedZenith: Double) -> Bool {
        if !t.isFinite || !(minSlope >= Self.guardMinSlope) {
            return false
        }
        let exactResidual = topocentricTrueZenith(jdDay + t / 1440.0, lat, longitude, elevation) - adjustedZenith
        return abs(exactResidual / lastSlope) <= Self.guardToleranceMinutes
    }

    private func secant(_ jdDay: Double, _ lat: Double, _ longitude: Double, _ elevation: Double, _ adjustedZenith: Double, _ guess: Double) -> (time: Double, minSlope: Double, lastSlope: Double) {
        var t0 = guess
        var t1 = guess + 0.5
        var f0 = topocentricTrueZenith(jdDay + t0 / 1440.0, lat, longitude, elevation, interpolate: true) - adjustedZenith
        var f1 = topocentricTrueZenith(jdDay + t1 / 1440.0, lat, longitude, elevation, interpolate: true) - adjustedZenith
        var minSlope = Double.greatestFiniteMagnitude
        var lastSlope = (f1 - f0) / (t1 - t0)
        var i = 0
        while i < 12 && abs(f1) > 1e-9 {
            let denom = f1 - f0
            if denom == 0 {
                break
            }
            lastSlope = denom / (t1 - t0)
            minSlope = min(minSlope, abs(lastSlope))
            let t2 = t1 - f1 * (t1 - t0) / denom
            t0 = t1
            f0 = f1
            t1 = t2
            f1 = topocentricTrueZenith(jdDay + t1 / 1440.0, lat, longitude, elevation, interpolate: true) - adjustedZenith
            i += 1
        }
        // not converged: a slope of 0 sends it to the exact path
        return (t1, abs(f1) > 1e-6 ? 0 : min(minSlope, abs(lastSlope)), lastSlope)
    }

    /// The times, in minutes after 0:00 UTC of the date, that belong to this date's sunrise or sunset.
    private static func riseSetWindowMinutes(_ longitude: Double, _ solarEvent: SolarEvent) -> (start: Double, end: Double) {
        let startHours = (solarEvent == .sunrise ? -6.0 : 6.0) - longitude / 15.0
        return (startHours * 60.0, (startHours + 24.0) * 60.0)
    }

    private func bracketRiseSet(_ jdDay: Double, _ latitude: Double, _ longitude: Double, _ elevation: Double, _ adjustedZenith: Double, _ solarEvent: SolarEvent) -> Double {
        let window = Self.riseSetWindowMinutes(longitude, solarEvent)
        let startHours = window.start / 60.0
        let hours = (window.end - window.start) / 60.0
        let direction = solarEvent == .sunrise ? 1.0 : -1.0
        let horizon = sin(toRadians(90.0 - adjustedZenith))
        // Estimate of |f''| in hours: daily rotation contributes about (2π/24)² · cos(latitude)
        let curvature = 0.1 * abs(cos(toRadians(latitude))) + 0.0001
        let search = CrossingSearch(curvature: curvature) { t in
            direction * (sin(toRadians(self.topocentric(jdDay + (startHours + t) / 24.0, latitude, longitude, elevation).trueElevation)) - horizon)
        }
        let b = search.function(hours)
        var crossing = search.find(0.0, hours, search.function(0.0), b)
        if crossing.isNaN && b == 0.0 {
            // Include a zero endpoint only when it crosses, rather than touches, the horizon
            if search.function(max(0.0, hours - Self.timeTolerance)) < 0.0 && search.function(hours + Self.timeTolerance) > 0.0 {
                crossing = hours
            }
        }
        return crossing.isNaN ? .nan : (startHours + crossing) * 60.0
    }

    /// Finds the first upward crossing of zero, as solarpositioning does.
    private struct CrossingSearch {
        let curvature: Double
        let function: (Double) -> Double

        func find(_ start: Double, _ end: Double, _ a: Double, _ b: Double) -> Double {
            let width = end - start
            let slope = (b - a) / width
            let slopeError = curvature * width / 2.0 + 2.0 * SPACalculator.roundingError / width
            // Interpolation bounds with the curvature estimate: slope error M·w/2, chord error M·w²/8
            // (https://dlmf.nist.gov/3.3.E5). Discard only intervals that cannot rise through zero; search left first.
            if slope + slopeError <= 0.0
                || ((a > 0.0) == (b > 0.0) && min(abs(a), abs(b)) > curvature * width * width / 8.0 + SPACalculator.roundingError) {
                return .nan
            }
            if a < 0.0 && b >= 0.0 && slope > slopeError {
                return refine(start, end, a, b)
            }
            if width <= SPACalculator.timeTolerance {
                return a < 0.0 && b > 0.0 ? end : .nan
            }
            var middle = start + width / 2.0
            var m = function(middle)
            // Keep a shallow crossing inside a bracket instead of splitting at zero, staying strictly inside the interval
            if m == 0.0 && (a != 0.0 || b != 0.0) {
                middle += min(SPACalculator.timeTolerance, width / 4.0)
                m = function(middle)
            }
            let left = find(start, middle, a, m)
            return left.isNaN ? find(middle, end, m, b) : left
        }

        /// ITP (Oliveira & Takahashi, https://doi.org/10.1145/3423597) with k1 = 0.2 / initial width, k2 = 2, n0 = 1.
        private func refine(_ start: Double, _ end: Double, _ a: Double, _ b: Double) -> Double {
            var start = start
            var end = end
            var a = a
            var b = b
            let scale = 0.2 / (end - start)
            // Maximum remaining width after a step; halved each time
            var maxWidth = SPACalculator.timeTolerance
            while maxWidth < end - start {
                maxWidth *= 2.0
            }
            while end - start > SPACalculator.timeTolerance {
                let width = end - start
                let middle = start + width / 2.0
                // Equal values can occur on a rounded zero; use the midpoint then
                let interpolated = a == b ? middle : start - a * width / (b - a)
                let towardsMiddle = middle - interpolated
                let step = min(scale * width * width, abs(towardsMiddle))
                let truncated = interpolated + (towardsMiddle.sign == .minus ? -step : step)
                let radius = max(0.0, maxWidth - width / 2.0)
                let trial = middle + max(-radius, min(radius, truncated - middle))
                let value = function(trial)
                if value > 0.0 {
                    end = trial
                    b = value
                } else {
                    start = trial
                    a = value
                }
                maxWidth /= 2.0
            }
            // Keep the later endpoint, so the next search cannot rediscover this crossing
            return end
        }
    }

    /// Return [solar noon](https://en.wikipedia.org/wiki/Noon#Solar_noon) (UTC) for the given day at the given location
    /// on earth. The the `NOAACalculator` implementation calculates true solar noon, while the `SunTimesCalculator`
    /// approximates it, calculating the time as halfway between sunrise and sunset.
    ///
    /// - Parameters:
    ///   - date: Used to calculate day of year.
    ///   - geoLocation: The location information used for astronomical calculating sun times.
    /// - Returns: the time in minutes from zero UTC
    public func getUTCNoon(date: Date, geoLocation: GeoLocation) -> Double {
        let julianDay = Self.julianDay(date, geoLocation)
        return cached(julianDay, ResultKey(geoLocation, .noon)) {
            Self.normalizeHours(solveNoonMidnight(julianDay, -geoLocation.lng, .noon) / 60)
        }
    }

    /// Return the [Universal Coordinated Time](https://en.wikipedia.org/wiki/Universal_Coordinated_Time) (UTC) of
    /// [solar midnight](https://en.wikipedia.org/wiki/Midnight) (UTC) for the given day at the given location. The
    /// `NOAACalculator`, the default calculator implementation calculates true solar midnight, something that can be
    /// calculated even in the Arctic / Antarctic where there may be no sunrise or sunset, while the
    /// `SunTimesCalculator` approximates it, calculating the time as 12 hours after halfway between sunrise and sunset,
    /// something that can't be calculated in Polar regions where there is no sunrise or sunset for part of the year.
    /// See [The Definition of *Chatzos*](https://kosherjava.com/2020/07/02/definition-of-chatzos/) for details on solar
    /// noon / midnight calculations.
    ///
    /// - Parameters:
    ///   - date: The `LocalDate` representing the date to calculate midnight for. The calculation will be for midnight
    ///     at the end of the day passed in.
    ///   - geoLocation: The location information used for astronomical calculation of solar times.
    /// - Returns: The UTC time of solar midnight in a 24-hour `double` format. 1:45:00 AM will return 1.75. If an error
    ///   was encountered in the calculation (expected behavior for the `SunTimesCalculator` at times of the
    ///   year in Polar regions), `Double.nan` will be returned.
    /// - SeeAlso: `getUTCNoon()`
    public func getUTCMidnight(date: Date, geoLocation: GeoLocation) -> Double {
        let julianDay = Self.julianDay(date, geoLocation)
        return cached(julianDay, ResultKey(geoLocation, .midnight)) {
            Self.normalizeHours(solveNoonMidnight(julianDay, -geoLocation.lng, .midnight) / 60)
        }
    }

    private func solveNoonMidnight(_ julianDay: Double, _ lonWest: Double, _ solarEvent: SolarEvent) -> Double {
        let lonEast = -lonWest
        let targetHourAngle = solarEvent == .noon ? 0.0 : 180.0
        var dayFraction = (solarEvent == .noon ? 0.5 : 1.0) - lonEast / 360.0
        for _ in 0..<3 {
            let sc = solarCoords(julianDay + dayFraction)
            let hourAngle = ((sc.nu + lonEast - sc.alpha - targetHourAngle).truncatingRemainder(dividingBy: 360) + 540).truncatingRemainder(dividingBy: 360) - 180
            dayFraction -= hourAngle / 360.0
        }
        return dayFraction * 1440.0
    }

    /// UTC hour at which the sun is due east (90) or due west (270), or NaN if it never is that day.
    /// Only 90 and 270 are supported; KosherJava throws `IllegalArgumentException` for anything else.
    public func getTimeAtAzimuth(date: Date, geoLocation: GeoLocation, azimuth targetAzimuth: Double) -> Double {
        precondition(targetAzimuth == 90.0 || targetAzimuth == 270.0, "The targetAzimuth must be 90 or 270. Other azimuth values are not supported")
        let localDate = Self.localDate(date, geoLocation)
        let julianDay = Self.julianDay(year: localDate.year, month: localDate.month, day: localDate.day)
        let solarNoonBase = 0.5 - (geoLocation.lng / 360.0)
        var dateTime = solarNoonBase + (targetAzimuth == 90.0 ? 0.25 : 0.75)
        for _ in 0..<4 {
            let jd = julianDay + dateTime
            let decl = solarCoords(jd).delta
            let ratio = tanDegrees(decl) / tanDegrees(geoLocation.lat)
            if ratio.isNaN || ratio > 1.0 || ratio < -1.0 {
                return .nan
            }
            let offset = (targetAzimuth == 90.0 ? -1.0 : 1.0) * (acosDegrees(ratio) / 360.0)
            dateTime = solarNoonBase + offset - (equationOfTime(jd) / 1440.0)
        }
        return Self.normalizeHours(dateTime * 24.0)
    }

    /// Observed (refraction-corrected) topocentric elevation of the sun in degrees at `instant`.
    public func getSolarElevation(instant: Date, geoLocation: GeoLocation) -> Double {
        topocentric(Self.julianDay(instant), geoLocation.lat, geoLocation.lng, geoLocation.elevation ?? 0).elevation
    }

    /// Topocentric azimuth of the sun in degrees, eastward from north, at `instant`.
    public func getSolarAzimuth(instant: Date, geoLocation: GeoLocation) -> Double {
        topocentric(Self.julianDay(instant), geoLocation.lat, geoLocation.lng, geoLocation.elevation ?? 0).azimuth
    }

    private func deltaTSeconds(_ julianDayUT: Double) -> Double {
        applyDeltaT ? (deltaTOverride ?? Self.estimateDeltaT(julianDayUT)) : 0.0
    }

    /// The year-and-month Delta T estimate KosherJava 3.1.0's SPACalculator uses, in seconds.
    private static func estimateDeltaT(_ julianDay: Double) -> Double {
        // Gregorian year and month from days since 1970-01-01 (Howard Hinnant's civil_from_days)
        let z = Int(floor(julianDay - 2440587.5)) + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let dayOfEra = z - era * 146097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shiftedMonth = (5 * dayOfYear + 2) / 153
        let month = shiftedMonth < 10 ? shiftedMonth + 3 : shiftedMonth - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        return estimateDeltaTForYear(Double(year) + (Double(month) - 0.5) / 12)
    }

    private static func estimateDeltaTForYear(_ year: Double) -> Double {
        let p = SPANutation.polynomial
        if year < -500 {
            return p((year - 1820) / 100.0, [-20, 0, 32])
        } else if year < 500 {
            return p(year / 100.0, [10583.6, -1014.41, 33.78311, -5.952053, -0.1798452, 0.022174192, 0.0090316521])
        } else if year < 1600 {
            return p((year - 1000) / 100.0, [1574.2, -556.01, 71.23472, 0.319781, -0.8503463, -0.005050998, 0.0083572073])
        } else if year < 1700 {
            return p(year - 1600, [120, -0.9808, -0.01532, 1.0 / 7129])
        } else if year < 1800 {
            return p(year - 1700, [8.83, 0.1603, -0.0059285, 0.00013336, -1.0 / 1174000])
        } else if year < 1860 {
            return p(year - 1800, [13.72, -0.332447, 0.0068612, 0.0041116, -0.00037436, 0.0000121272, -0.0000001699, 0.000000000875])
        } else if year < 1900 {
            return p(year - 1860, [7.62, 0.5737, -0.251754, 0.01680668, -0.0004473624, 1.0 / 233174])
        } else if year < 1920 {
            return p(year - 1900, [-2.79, 1.494119, -0.0598939, 0.0061966, -0.000197])
        } else if year < 1941 {
            return p(year - 1920, [21.20, 0.84493, -0.076100, 0.0020936])
        } else if year < 1961 {
            return p(year - 1950, [29.07, 0.407, -1.0 / 233, 1.0 / 2547])
        } else if year < 1986 {
            return p(year - 1975, [45.45, 1.067, -1.0 / 260, -1.0 / 718])
        } else if year < 2005 {
            return p(year - 2000, [63.86, 0.3345, -0.060374, 0.0017275, 0.000651814, 0.00002373599])
        } else if year < 2015 {
            return p(year - 2005, [64.69, 0.2930])
        } else if year < 2026.5 {
            // the branches join in value and slope at 2015 and 2026.5
            return p(year - 2015, [67.62, 0.2930, 0.08753166427153103, -0.020049795884351372, 0.0009758496126416308])
        }
        return p(year - 2026.5, [69.14, 0.28805287963416737, 0.0057380400318460655]) // extrapolated beyond 3000
    }

    /// [L (degrees), B (degrees), R (AU), Δψ (degrees), Δε (degrees)]
    private static func exactSeries(_ jme: Double, _ jce: Double) -> [Double] {
        let nutation = SPANutation.nutation(jce)
        return [toDegrees(VSOP87Earth.sumSeries(VSOP87Earth.l, jme)), toDegrees(VSOP87Earth.sumSeries(VSOP87Earth.b, jme)),
                VSOP87Earth.sumSeries(VSOP87Earth.r, jme), nutation.deltaPsi, nutation.deltaEpsilon]
    }

    private func interpolatedSeries(_ jde: Double) -> [Double] {
        let start = floor(jde - 0.5) + 0.5
        stateLock.lock()
        var window = seriesWindows.first { $0.start == start }
        stateLock.unlock()
        if window == nil {
            let nodes = (0..<Self.interpolationNodes).map { k in
                let jce = (start + Double(k) / Double(Self.interpolationNodes - 1) - Self.julianDayJan12000) / Self.julianDaysPerCentury
                return Self.exactSeries(jce / 10.0, jce)
            }
            let new = SeriesWindow(start: start, nodes: nodes)
            window = new
            stateLock.lock()
            seriesWindows = [new] + seriesWindows.prefix(Self.interpolationWindows - 1)
            stateLock.unlock()
        }
        let x = (jde - start) * Double(Self.interpolationNodes - 1)
        var result = [Double](repeating: 0, count: 5)
        for i in 0..<Self.interpolationNodes {
            var weight = 1.0
            for j in 0..<Self.interpolationNodes where j != i {
                weight *= (x - Double(j)) / Double(i - j)
            }
            for c in 0..<5 {
                result[c] += weight * window!.nodes[i][c]
            }
        }
        return result
    }

    /// Geocentric apparent right ascension (alpha), declination (delta), true obliquity (epsilon), apparent sidereal
    /// time at Greenwich (nu), all in degrees, and the earth-sun distance in AU.
    private func solarCoords(_ julianDayUT: Double, interpolate: Bool = false) -> (alpha: Double, delta: Double, epsilon: Double, nu: Double, radius: Double) {
        let jde = julianDayUT + deltaTSeconds(julianDayUT) / 86400.0
        let jce = (jde - Self.julianDayJan12000) / Self.julianDaysPerCentury
        let jc = (julianDayUT - Self.julianDayJan12000) / Self.julianDaysPerCentury
        let jme = jce / 10.0
        let series = interpolate ? interpolatedSeries(jde) : Self.exactSeries(jme, jce)
        let radius = series[2]
        let theta = (series[0] + 180.0).truncatingRemainder(dividingBy: 360.0)
        let beta = -series[1]
        let deltaPsi = series[3]
        let epsilon = Self.meanObliquity(jme) + series[4]
        let aberration = -20.4898 / (3600.0 * radius)
        let lambda = theta + deltaPsi + aberration
        var nu0 = 280.46061837 + 360.98564736629 * (julianDayUT - Self.julianDayJan12000)
            + 0.000387933 * jc * jc - jc * jc * jc / 38710000.0
        nu0 = Self.normalizeDegrees(nu0)
        let nu = nu0 + deltaPsi * cosDegrees(epsilon)
        let alpha = Self.normalizeDegrees(toDegrees(atan2(
            sinDegrees(lambda) * cosDegrees(epsilon) - tanDegrees(beta) * sinDegrees(epsilon),
            cosDegrees(lambda))))
        let delta = asinDegrees(sinDegrees(beta) * cosDegrees(epsilon) + cosDegrees(beta) * sinDegrees(epsilon) * sinDegrees(lambda))
        return (alpha, delta, epsilon, nu, radius)
    }

    /// True topocentric elevation (no refraction), observed elevation and azimuth, in degrees.
    private func topocentric(_ julianDayUT: Double, _ latitude: Double, _ longitude: Double, _ elevationMeters: Double, interpolate: Bool = false) -> (trueElevation: Double, elevation: Double, azimuth: Double) {
        let sc = solarCoords(julianDayUT, interpolate: interpolate)
        let h = Self.normalizeDegrees((sc.nu + longitude - sc.alpha).truncatingRemainder(dividingBy: 360.0))
        // equatorial horizontal parallax of the sun
        let xi = 8.794 / (3600.0 * sc.radius)
        let u = atan(0.99664719 * tanDegrees(latitude))
        let x = cos(u) + (elevationMeters / 6378140.0) * cosDegrees(latitude)
        let y = 0.99664719 * sin(u) + (elevationMeters / 6378140.0) * sinDegrees(latitude)
        let deltaAlpha = toDegrees(atan2(-x * sinDegrees(xi) * sinDegrees(h), cosDegrees(sc.delta) - x * sinDegrees(xi) * cosDegrees(h)))
        let deltaPrime = toDegrees(atan2((sinDegrees(sc.delta) - y * sinDegrees(xi)) * cosDegrees(deltaAlpha),
                                         cosDegrees(sc.delta) - x * sinDegrees(xi) * cosDegrees(h)))
        let hPrime = h - deltaAlpha
        let e0 = asinDegrees(sinDegrees(latitude) * sinDegrees(deltaPrime) + cosDegrees(latitude) * cosDegrees(deltaPrime) * cosDegrees(hPrime))
        let e = e0 + refractionCorrection(e0)
        let gamma = toDegrees(atan2(sinDegrees(hPrime), cosDegrees(hPrime) * sinDegrees(latitude) - tanDegrees(deltaPrime) * cosDegrees(latitude)))
        let azimuth = Self.normalizeDegrees((gamma + 180.0).truncatingRemainder(dividingBy: 360.0))
        return (e0, e, azimuth)
    }

    private func topocentricTrueZenith(_ julianDayUT: Double, _ latitude: Double, _ longitude: Double, _ elevationMeters: Double, interpolate: Bool = false) -> Double {
        90.0 - topocentric(julianDayUT, latitude, longitude, elevationMeters, interpolate: interpolate).trueElevation
    }

    private func refractionCorrection(_ trueElevation: Double) -> Double {
        // KosherJava uses the fixed solar radius here, only as a below-horizon cutoff
        if trueElevation < -1.0 * (solarRadius + refraction) {
            return 0.0
        }
        return (pressure / 1010.0) * (283.0 / (273.0 + temperature)) * 1.02 / (60.0 * tanDegrees(trueElevation + 10.3 / (trueElevation + 5.11)))
    }

    /// Equation of time in minutes.
    private func equationOfTime(_ julianDayUT: Double) -> Double {
        let sc = solarCoords(julianDayUT)
        let jde = julianDayUT + deltaTSeconds(julianDayUT) / 86400.0
        let jme = (jde - Self.julianDayJan12000) / Self.julianDaysPerCentury / 10.0
        var l0 = 280.4664567 + jme * (360007.6982779 + jme * (0.03032028
            + jme * (1.0 / 49931.0 - jme * (1.0 / 15300.0 + jme / 2000000.0))))
        l0 = Self.normalizeDegrees(l0)
        let deltaPsi = SPANutation.nutation((jde - Self.julianDayJan12000) / Self.julianDaysPerCentury).deltaPsi
        var e = l0 - 0.0057183 - sc.alpha + deltaPsi * cosDegrees(sc.epsilon)
        e = Self.normalizeDegrees(e + 180) - 180
        return e * 4.0
    }

    private static func meanObliquity(_ jme: Double) -> Double {
        let u = jme / 10.0
        let seconds = 84381.448 - 4680.93 * u - 1.55 * u * u + 1999.25 * pow(u, 3) - 51.38 * pow(u, 4)
            - 249.67 * pow(u, 5) - 39.05 * pow(u, 6) + 7.12 * pow(u, 7) + 27.87 * pow(u, 8)
            + 5.79 * pow(u, 9) + 2.45 * pow(u, 10)
        return seconds / 3600.0
    }
}
