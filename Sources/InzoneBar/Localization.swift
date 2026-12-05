import Foundation

/// Tiny in-app localisation: English source strings, Thai translations looked up by the English text.
/// The language is switched at runtime from the menu (stored in UserDefaults "lang").
enum AppLanguage: String, CaseIterable, Identifiable {
    case en, th
    var id: String { rawValue }
    var title: String { self == .en ? "English" : "ไทย" }

    static var current: AppLanguage {
        if let s = UserDefaults.standard.string(forKey: "lang"), let l = AppLanguage(rawValue: s) { return l }
        return Locale.preferredLanguages.first?.hasPrefix("th") == true ? .th : .en
    }
}

/// Translate an English UI string into the current language.
func L(_ en: String) -> String {
    guard AppLanguage.current == .th else { return en }
    return thai[en] ?? en
}

private let thai: [String: String] = [
    // header / status
    "USB transceiver not found": "ไม่พบตัวรับ USB",
    "Headset off / not connected": "หูฟังปิดอยู่ / ไม่ได้เชื่อมต่อ",
    "Connected": "เชื่อมต่อแล้ว",
    "Charging": "กำลังชาร์จ",
    "Mic detached": "ไม่ได้เสียบไมค์",
    "Mic muted": "ไมค์ปิดเสียง",
    "Plug in the INZONE H9 II USB transceiver (2.4 GHz) and set its switch to PC.\n\nThe app cannot control the headset when the switch is on OTHER or when it is connected directly by USB-C.":
        "เสียบตัวรับ USB (2.4 GHz) ของ INZONE H9 II แล้วตั้งสวิตช์ที่ตัวรับเป็น PC\n\nถ้าสวิตช์อยู่ที่ OTHER หรือเสียบสาย USB-C เข้าหูฟังตรงๆ แอปจะคุมไม่ได้",
    "Transceiver found — turn on the headset, then press Refresh": "พบตัวรับแล้ว — เปิดหูฟัง แล้วกด รีเฟรช",
    // noise control
    "Noise Control": "ตัดเสียงรบกวน",
    "Off": "ปิด",
    "Noise Cancel": "ตัดเสียง (NC)",
    "Ambient": "เสียงรอบข้าง",
    "Ambient level": "ระดับเสียงรอบข้าง",
    "Focus on Voice": "เน้นเสียงพูด (Focus on Voice)",
    "NC button & power-on mode": "ตั้งค่าปุ่ม NC และตอนเปิดเครื่อง",
    "NC/AMB button cycles through:": "กดปุ่ม NC/AMB บนหูฟังแล้ววนระหว่าง:",
    "Mode at power-on": "โหมดตอนเปิดเครื่อง",
    "Last used": "ใช้ค่าล่าสุด",
    // sound & mic
    "Sound & Mic": "เสียง & ไมค์",
    "Game/Chat balance is set with the dial on the headset": "สมดุล Game/Chat ปรับที่ปุ่มหมุนบนหูฟัง",
    // EQ
    "Reset": "รีเซ็ต",
    "Active · applies to Game audio": "ทำงานอยู่ · ใช้กับเสียง Game",
    "Music": "เพลง",
    "Movie": "หนัง",
    "Vocal": "เสียงพูด",
    "\"INZONE H9 II - Game\" output not found (set the transceiver switch to PC)":
        "ไม่พบ output \"INZONE H9 II - Game\" (สวิตช์ที่ตัวรับต้องอยู่ที่ PC)",
    // system
    "System": "ระบบ",
    "Auto power off": "ปิดเครื่องอัตโนมัติ",
    "Never": "ไม่ปิด",
    "5 min": "5 นาที", "15 min": "15 นาที", "30 min": "30 นาที",
    "1 hour": "1 ชั่วโมง", "3 hours": "3 ชั่วโมง",
    "Voice guidance": "เสียงแนะนำ (Voice guidance)",
    "Turn on Bluetooth at power-on": "เปิด Bluetooth ทันทีเมื่อเปิดหูฟัง",
    "Headset reports Bluetooth value = %d (meaning unknown)": "หูฟังรายงานค่า Bluetooth = %d (ยังไม่รู้ว่าหมายถึงอะไร)",
    "Language": "ภาษา",
    "Launch at login": "เปิดตอน login",
    "Refresh": "รีเฟรช",
    "Quit": "ออก",
    // errors
    "INZONE H9 II USB transceiver not found": "ไม่พบตัวรับ USB ของ INZONE H9 II",
    "Failed to send command to the transceiver": "ส่งคำสั่งไปที่ตัวรับไม่สำเร็จ",
    "Headset did not respond (event 0x%02X) — is it turned on?": "หูฟังไม่ตอบ (event 0x%02X) — เปิดหูฟังอยู่ไหม?",
    "Couldn't set launch at login: ": "ตั้งเปิดตอน login ไม่ได้: ",
]
