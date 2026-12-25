//
//  DafYomiCalculator.swift
//  YidKitiOS
//
//  Created by Daniel Smith on 12/21/23.
//

import Foundation

/// This class calculates the Daf Yomi Bavli page (daf) for a given date. To calculate Daf Yomi Yerushalmi use the
/// `YerushalmiYomiCalculator`. The library may cover Mishna Yomi etc. at some point in the future.
public class DafYomiCalculator {
    /// The Julian day of `date`'s calendar day in the device's time zone.
    private static func julianDay(_ date: Date) -> Double {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return HorizonAdjustingCalculator.julianDay(year: day.year!, month: day.month!, day: day.day!)
    }

    private static let dafYomiStart = Calendar.current.date(from: DateComponents(year: 1923, month: 9, day: 11))!
	private static let dafYomiJulianStart = julianDay(dafYomiStart)
    private static let shekalimChangeDay = Calendar.current.date(from: DateComponents(year: 1975, month: 6, day: 24))!
	private static let shekalimJulianChangeDay = julianDay(shekalimChangeDay)
    
    private static let dafYomiYerushalmiStart = Calendar.current.date(from: DateComponents(year: 1980, month: 2, day: 2))!
    private static let dayMillis = 1000 * 60 * 60 * 24
    private static let wholeShasDafsYerushalmi = 1554
    
    private static let blattPerMasechtaBavli = [ 64, 157, 105, 121, 22, 88, 56, 40, 35, 31, 32, 29, 27, 122, 112, 91, 66, 49, 90, 82, 119, 119, 176, 113, 24, 49, 76, 14, 120, 110, 142, 61, 34, 34, 28, 22, 4, 9, 5, 73]
    
    private static let blattPerMasechtaYerushalmi = [ 68, 37, 34, 44, 31, 59, 26, 33, 28, 20, 13, 92, 65, 71, 22, 22, 42, 26, 26, 33, 34, 22, 19, 85, 72, 47, 40, 47, 54, 48, 44, 37, 34, 44, 9, 57, 37, 19, 13 ]
    
    /// Returns the [Daf Yomi](http://en.wikipedia.org/wiki/Daf_yomi) [Bavli](http://en.wikipedia.org/wiki/Talmud) `Daf`
    /// for a given date. The first Daf Yomi cycle started on Rosh Hashana 5684 (September 11, 1923) and calculations
    /// prior to this date will result in an IllegalArgumentException thrown. For historical calculations (supported by
    /// this method), it is important to note that a change in length of the cycle was instituted starting in the eighth
    /// Daf Yomi cycle beginning on June 24, 1975. The Daf Yomi Bavli cycle has a single masechta of the Talmud
    /// Yerushalmi - Shekalim as part of the cycle. Unlike the Bavli where the number of daf per masechta was
    /// standardized since the original [Bomberg Edition](http://en.wikipedia.org/wiki/Daniel_Bomberg) published from
    /// 1520 - 1523, there is no uniform page length in the Yerushalmi. The early cycles had the Yerushalmi Shekalim
    /// length of 13 days following the
    /// [Slavuta/Zhytomyr](https://he.wikipedia.org/wiki/%D7%93%D7%A4%D7%95%D7%A1_%D7%A1%D7%9C%D7%90%D7%95%D7%95%D7%99%D7%98%D7%90)
    /// Shas used by [Rabbi Meir Shapiro](http://en.wikipedia.org/wiki/Meir_Shapiro). With the start of the eighth Daf
    /// Yomi cycle beginning on June 24, 1975 the length of the Yerushalmi Shekalim was changed from 13 to 22 daf to
    /// follow the [Vilna Shas](https://en.wikipedia.org/wiki/Vilna_Edition_Shas) that is in common use today.
    ///
    /// - Parameter cal: The JewishCalendar date for calculation. TODO: this can be changed to use a regular
    ///   GregorianCalendar since there is nothing specific to the JewishCalendar in this class.
    /// - Returns: the `Daf`.
    public static func getDafYomiBavli(cal: JewishCalendar) -> Daf? {
        /*
         * The number of daf per masechta. Since the number of blatt in Shekalim changed on the 8th Daf Yomi cycle
         * beginning on June 24, 1975 from 13 to 22, the actual calculation for blattPerMasechta[4] will later be
         * adjusted based on the cycle.
         */
        var blattPerMasechta = blattPerMasechtaBavli
        
        let calendar = cal.gregDate
        
		let julianDay = Int(julianDay(calendar))
        var cycleNo = 0
        var dafNo = 0
        if (calendar.compare(dafYomiStart) == .orderedAscending) {
            return nil
        }
        if (calendar.compare(shekalimChangeDay) == .orderedSame || calendar.compare(shekalimChangeDay) == .orderedDescending) {
            cycleNo = 8 + ((julianDay - Int(shekalimJulianChangeDay)) ~/ 2711)
            dafNo = (julianDay - Int(shekalimJulianChangeDay)) % 2711
        } else {
            cycleNo = 1 + ((julianDay - Int(dafYomiJulianStart)) ~/ 2702)
            dafNo = (julianDay - Int(dafYomiJulianStart)) % 2702
        }
        
        var total = 0
        var masechta = -1
        var blatt = 0
        
        // Fix Shekalim for old cycles.
        if (cycleNo <= 7) {
            blattPerMasechta[4] = 13
        } else {
            blattPerMasechta[4] = 22 // correct any change that may have been changed from a prior calculation
        }
        
        // Finally find the daf.
        for j in 0..<blattPerMasechta.count {
            masechta += 1
            total = total + blattPerMasechta[j] - 1
            if (dafNo < total) {
                blatt = 1 + blattPerMasechta[j] - (total - dafNo)
                // Fiddle with the weird ones near the end.
                if (masechta == 36) {
                    blatt += 21
                } else if (masechta == 37) {
                    blatt += 24
                } else if (masechta == 38) {
                    blatt += 32
                }
                return Daf(masechta: masechta, daf: blatt, dafType: .bavli)
            }
        }
        
        return nil
    }
    
    /// Returns the [Daf Yomi](https://en.wikipedia.org/wiki/Daf_Yomi)
    /// [Yerusalmi](https://en.wikipedia.org/wiki/Jerusalem_Talmud) page (`Daf`) for a given date. The first Daf Yomi
    /// cycle started on 15 Shevat (Tu Bishvat), 5740 (February, 2, 1980) and calculations prior to this date will
    /// result in an IllegalArgumentException thrown. nil will be returned on Tisha B'Av or Yom Kippur.
    ///
    /// - Parameter cal: the calendar date for calculation
    /// - Returns: the `Daf` or nil if the date is on Tisha B'Av or Yom Kippur.
    public static func getDafYomiYerushalmi(cal: JewishCalendar) -> Daf? {
        var masechta = 0
        
        // There isn't Daf Yomi on Yom Kippur or Tisha B'Av.
        if cal.isYomKippur || cal.isTishaBeav || cal.gregDate < dafYomiYerushalmiStart {
            return nil
        }
        
        let calendar = Calendar.current
        let requested = calendar.startOfDay(for: cal.gregDate)
        var prevCycle = calendar.startOfDay(for: dafYomiYerushalmiStart)
        var nextCycle = getNextCycleStart(prevCycle)

        // Go cycle by cycle until the requested date is before the next one
        while requested >= nextCycle {
            prevCycle = nextCycle
            nextCycle = getNextCycleStart(prevCycle)
        }

        // Get the number of days from cycle start until request.
        // Count calendar days, not 86400-second blocks, so a DST change in between doesn't lose a day
        let dafNo = calendar.dateComponents([.day], from: prevCycle, to: requested).day!
                
        // Get the number of special day to subtract
        let specialDays = getNumSpecialDays(start: prevCycle, end: requested)
        var total = dafNo - specialDays
        
        // Finally find the daf.
        for len in blattPerMasechtaYerushalmi {
            if total < len {
                return Daf(masechta: masechta, daf: total + 1, dafType: .yerushalmi)
            }
            total -= len
            masechta += 1
        }
        
        return nil
    }
    
    /// The first day of the cycle after the one that starts on `cycleStart`. The cycle's end is inclusive, so a skipped
    /// day among the days it was extended by extends it again.
    private static func getNextCycleStart(_ cycleStart: Date) -> Date {
        let calendar = Calendar.current
        func adding(_ days: Int, to date: Date) -> Date { calendar.date(byAdding: .day, value: days, to: date)! }
        var endDate = adding(wholeShasDafsYerushalmi - 1, to: cycleStart)
        var specialDays = getNumSpecialDays(start: cycleStart, end: endDate)
        while specialDays > 0 {
            let newStart = adding(1, to: endDate)
            endDate = adding(specialDays, to: endDate)
            specialDays = getNumSpecialDays(start: newStart, end: endDate)
        }
        return adding(1, to: endDate)
    }

    private static func getNumSpecialDays(start: Date, end: Date) -> Int{
        let endYear = JewishDate(date: end).year
        
        var curYear = JewishDate(date: start).year
        var ret = 0
        while curYear <= endYear {
            // Yom Kippur
            if isBetween(start, JewishDate(withJewishYear: curYear, andMonth: .tishrei, andDay: 10).gregDate, end) {
                ret += 1
            }
            
            // Tisha B'Av, pushed to Sunday when 9 Av is Shabbos
            var tishaBeav = JewishDate(withJewishYear: curYear, andMonth: .av, andDay: 9)
            if tishaBeav.dow == .saturday {
                tishaBeav = JewishDate(withJewishYear: curYear, andMonth: .av, andDay: 10)
            }
            if isBetween(start, tishaBeav.gregDate, end) {
                ret += 1
            }
            
            curYear += 1
        }
        
        return ret
    }
    
    /// Whether `date` is on or after `start` and on or before `end`, by calendar day. A cycle can start on, or be
    /// extended to start on, Yom Kippur or Tisha B'Av, so the start day is counted.
    private static func isBetween(_ start: Date, _ date: Date, _ end: Date) -> Bool {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        return calendar.startOfDay(for: start) <= day && day <= calendar.startOfDay(for: end)
    }
}
