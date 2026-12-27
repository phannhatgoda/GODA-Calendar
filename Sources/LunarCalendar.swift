import Foundation

struct LunarDate: Equatable, Hashable {
    let day: Int
    let month: Int
    let year: Int
    let isLeap: Bool
    let julianDay: Int

    var shortText: String {
        if day == 1 {
            return isLeap ? "1/\(month)N" : "1/\(month)"
        }
        return "\(day)"
    }

    var compactMonthDay: String {
        isLeap ? "\(day)/\(month)N" : "\(day)/\(month)"
    }

    var fullText: String {
        let leapText = isLeap ? " (nhuận)" : ""
        return "\(day)/\(month)\(leapText)/\(year) ÂL"
    }

    var canChiDay: String {
        let can = VietnameseLunar.can[(julianDay + 9) % 10]
        let chi = VietnameseLunar.chi[(julianDay + 1) % 12]
        return "\(can) \(chi)"
    }

    var canChiMonth: String {
        let canIndex = (year * 12 + month + 3) % 10
        let chiIndex = (month + 1) % 12
        return "\(VietnameseLunar.can[canIndex]) \(VietnameseLunar.chi[chiIndex])"
    }

    var canChiYear: String {
        let canIndex = (year + 6) % 10
        let chiIndex = (year + 8) % 12
        return "\(VietnameseLunar.can[canIndex]) \(VietnameseLunar.chi[chiIndex])"
    }

    var isSpecialLunarDay: Bool {
        day == 1 || day == 15
    }
}

struct VietnameseHoliday: Equatable {
    let name: String
    let isMajor: Bool
}

/// Thuật toán chuyển đổi Dương lịch - Âm lịch Việt Nam theo Hồ Ngọc Đức (múi giờ UTC+7).
enum VietnameseLunar {
    static let timeZone: Double = 7.0
    static let can = ["Giáp", "Ất", "Bính", "Đinh", "Mậu", "Kỷ", "Canh", "Tân", "Nhâm", "Quý"]
    static let chi = ["Tý", "Sửu", "Dần", "Mão", "Thìn", "Tỵ", "Ngọ", "Mùi", "Thân", "Dậu", "Tuất", "Hợi"]

    static let vietnamTimeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? TimeZone(secondsFromGMT: 7 * 3600)!

    static func lunarDate(from date: Date, calendar: Calendar = .current) -> LunarDate {
        let components = calendar.dateComponents([.day, .month, .year], from: date)
        let dd = components.day ?? 1
        let mm = components.month ?? 1
        let yy = components.year ?? 2026
        return convertSolarToLunar(dd: dd, mm: mm, yy: yy, timeZone: timeZone)
    }

    static func convertSolarToLunar(dd: Int, mm: Int, yy: Int, timeZone: Double = 7.0) -> LunarDate {
        let dayNumber = jdFromDate(dd: dd, mm: mm, yy: yy)
        let k = Int(floor((Double(dayNumber) - 2415021.076998695) / 29.530588853))
        var monthStart = getNewMoonDay(k: k + 1, timeZone: timeZone)
        if monthStart > dayNumber {
            monthStart = getNewMoonDay(k: k, timeZone: timeZone)
        }
        var a11 = getLunarMonth11(yy: yy, timeZone: timeZone)
        var b11 = a11
        var lunarYear: Int
        if a11 >= monthStart {
            lunarYear = yy
            a11 = getLunarMonth11(yy: yy - 1, timeZone: timeZone)
        } else {
            lunarYear = yy + 1
            b11 = getLunarMonth11(yy: yy + 1, timeZone: timeZone)
        }
        let lunarDay = dayNumber - monthStart + 1
        let diff = Int(floor(Double(monthStart - a11) / 29.0))
        var lunarLeap = false
        var lunarMonth = diff + 11
        if b11 - a11 > 365 {
            let leapMonthDiff = getLeapMonthOffset(a11: a11, timeZone: timeZone)
            if diff >= leapMonthDiff {
                lunarMonth = diff + 10
                if diff == leapMonthDiff {
                    lunarLeap = true
                }
            }
        }
        if lunarMonth > 12 {
            lunarMonth -= 12
        }
        if lunarMonth >= 11 && diff < 4 {
            lunarYear -= 1
        }
        return LunarDate(day: lunarDay, month: lunarMonth, year: lunarYear, isLeap: lunarLeap, julianDay: dayNumber)
    }

    static func holiday(for solarDate: Date, lunar: LunarDate? = nil, calendar: Calendar = .current) -> VietnameseHoliday? {
        let c = calendar.dateComponents([.day, .month], from: solarDate)
        let sd = c.day ?? 0
        let sm = c.month ?? 0
        let l = lunar ?? lunarDate(from: solarDate, calendar: calendar)

        // Check major solar holidays first
        switch (sd, sm) {
        case (1, 1): return VietnameseHoliday(name: "Tết Dương lịch", isMajor: true)
        case (30, 4): return VietnameseHoliday(name: "Giải phóng miền Nam", isMajor: true)
        case (1, 5): return VietnameseHoliday(name: "Quốc tế Lao động", isMajor: true)
        case (2, 9): return VietnameseHoliday(name: "Quốc khánh", isMajor: true)
        case (14, 2): return VietnameseHoliday(name: "Lễ Tình nhân", isMajor: false)
        case (8, 3): return VietnameseHoliday(name: "Quốc tế Phụ nữ", isMajor: false)
        case (1, 6): return VietnameseHoliday(name: "Quốc tế Thiếu nhi", isMajor: false)
        case (20, 10): return VietnameseHoliday(name: "Phụ nữ Việt Nam", isMajor: false)
        case (20, 11): return VietnameseHoliday(name: "Nhà giáo Việt Nam", isMajor: false)
        case (24, 12): return VietnameseHoliday(name: "Đêm Giáng sinh", isMajor: false)
        case (25, 12): return VietnameseHoliday(name: "Giáng sinh", isMajor: false)
        default: break
        }

        // Check Vietnamese lunar holidays (skip leap month)
        if !l.isLeap {
            switch (l.day, l.month) {
            case (1, 1): return VietnameseHoliday(name: "Mùng 1 Tết Nguyên Đán", isMajor: true)
            case (2, 1): return VietnameseHoliday(name: "Mùng 2 Tết", isMajor: true)
            case (3, 1): return VietnameseHoliday(name: "Mùng 3 Tết", isMajor: true)
            case (15, 1): return VietnameseHoliday(name: "Rằm tháng Giêng", isMajor: false)
            case (3, 3): return VietnameseHoliday(name: "Tết Hàn Thực", isMajor: false)
            case (10, 3): return VietnameseHoliday(name: "Giỗ Tổ Hùng Vương", isMajor: true)
            case (15, 4): return VietnameseHoliday(name: "Lễ Phật Đản", isMajor: false)
            case (5, 5): return VietnameseHoliday(name: "Tết Đoan Ngọ", isMajor: false)
            case (15, 7): return VietnameseHoliday(name: "Lễ Vu Lan", isMajor: false)
            case (15, 8): return VietnameseHoliday(name: "Tết Trung Thu", isMajor: false)
            case (23, 12): return VietnameseHoliday(name: "Ông Công Ông Táo", isMajor: false)
            default: break
            }
        }

        // Check Giao thừa (last day of lunar year)
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: solarDate) {
            let tomorrowLunar = lunarDate(from: tomorrow, calendar: calendar)
            if tomorrowLunar.day == 1 && tomorrowLunar.month == 1 && !tomorrowLunar.isLeap {
                return VietnameseHoliday(name: "Giao thừa (Tất niên)", isMajor: true)
            }
        }

        return nil
    }

    static func jdFromDate(dd: Int, mm: Int, yy: Int) -> Int {
        let a = (14 - mm) / 12
        let y = yy + 4800 - a
        let m = mm + 12 * a - 3
        var jd = dd + (153 * m + 2) / 5 + 365 * y + y / 4 - y / 100 + y / 400 - 32045
        if jd < 2299161 {
            jd = dd + (153 * m + 2) / 5 + 365 * y + y / 4 - 32083
        }
        return jd
    }

    static func getNewMoonDay(k: Int, timeZone: Double) -> Int {
        let T = Double(k) / 1236.85
        let T2 = T * T
        let T3 = T2 * T
        let dr = Double.pi / 180.0
        var Jd1 = 2415020.75933 + 29.53058868 * Double(k) + 0.0001178 * T2 - 0.000000155 * T3
        Jd1 += 0.00033 * sin((166.56 + 132.87 * T - 0.009173 * T2) * dr)
        let M = 359.2242 + 29.10535608 * Double(k) - 0.0000333 * T2 - 0.00000347 * T3
        let Mpr = 306.0253 + 385.81691806 * Double(k) + 0.0107306 * T2 + 0.00001236 * T3
        let F = 21.2964 + 390.67050646 * Double(k) - 0.0016528 * T2 - 0.00000239 * T3
        var C1 = (0.1734 - 0.000393 * T) * sin(M * dr) + 0.0021 * sin(2 * dr * M)
        C1 = C1 - 0.4068 * sin(Mpr * dr) + 0.0161 * sin(dr * 2 * Mpr)
        C1 = C1 - 0.0004 * sin(dr * 3 * Mpr)
        C1 = C1 + 0.0104 * sin(dr * 2 * F) - 0.0051 * sin(dr * (M + Mpr))
        C1 = C1 - 0.0074 * sin(dr * (M - Mpr)) + 0.0004 * sin(dr * (2 * F + M))
        C1 = C1 - 0.0004 * sin(dr * (2 * F - M)) - 0.0006 * sin(dr * (2 * F + Mpr))
        C1 = C1 + 0.0010 * sin(dr * (2 * F - Mpr)) + 0.0005 * sin(dr * (2 * Mpr + M))
        let deltat: Double
        if T < -11 {
            deltat = 0.001 + 0.000839 * T + 0.0002261 * T2 - 0.00000845 * T3 - 0.000000081 * T * T3
        } else {
            deltat = -0.000278 + 0.000265 * T + 0.000262 * T2
        }
        let JdNew = Jd1 + C1 - deltat
        return Int(floor(JdNew + 0.5 + timeZone / 24.0))
    }

    static func getSunLongitude(jdn: Int, timeZone: Double) -> Int {
        let T = (Double(jdn) - 0.5 - timeZone / 24.0 - 2451545.0) / 36525.0
        let T2 = T * T
        let dr = Double.pi / 180.0
        let M = 357.52910 + 35999.05030 * T - 0.0001559 * T2 - 0.00000048 * T * T2
        let L0 = 280.46645 + 36000.76983 * T + 0.0003032 * T2
        var DL = (1.914600 - 0.004817 * T - 0.000014 * T2) * sin(dr * M)
        DL = DL + (0.019993 - 0.000101 * T) * sin(dr * 2 * M) + 0.000290 * sin(dr * 3 * M)
        var L = L0 + DL
        L = L * dr
        L = L - Double.pi * 2 * floor(L / (Double.pi * 2))
        return Int(floor(L / Double.pi * 6.0))
    }

    static func getLunarMonth11(yy: Int, timeZone: Double) -> Int {
        let off = jdFromDate(dd: 31, mm: 12, yy: yy) - 2415021
        let k = Int(floor(Double(off) / 29.530588853))
        var nm = getNewMoonDay(k: k, timeZone: timeZone)
        let sunLong = getSunLongitude(jdn: nm, timeZone: timeZone)
        if sunLong >= 9 {
            nm = getNewMoonDay(k: k - 1, timeZone: timeZone)
        }
        return nm
    }

    static func getLeapMonthOffset(a11: Int, timeZone: Double) -> Int {
        let k = Int(floor((Double(a11) - 2415021.076998695) / 29.530588853 + 0.5))
        var last = 0
        var i = 1
        var arc = getSunLongitude(jdn: getNewMoonDay(k: k + i, timeZone: timeZone), timeZone: timeZone)
        repeat {
            last = arc
            i += 1
            arc = getSunLongitude(jdn: getNewMoonDay(k: k + i, timeZone: timeZone), timeZone: timeZone)
        } while arc != last && i < 14
        return i - 1
    }
}
