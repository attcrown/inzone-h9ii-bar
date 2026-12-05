# InzoneBar

A macOS menu bar app for the **Sony INZONE H9 II** gaming headset. Sony's INZONE Hub only runs on Windows; InzoneBar gives Mac users the same headset settings plus a system EQ.

English / ไทย UI (switch in the menu). [ภาษาไทยด้านล่าง](#ภาษาไทย)

<p align="center">
  <img src="docs/screenshot-en.png" width="340" alt="InzoneBar menu (English)">
  &nbsp;&nbsp;
  <img src="docs/screenshot-th.png" width="340" alt="InzoneBar menu (Thai)">
</p>

## Features
- Battery level and charging status in the menu bar
- Noise control: Off / Noise Cancel / Ambient, ambient level (1–20), Focus on Voice
- NC button cycle modes and the mode used at power-on
- Sidetone level, Game/Chat balance display, mic attached / muted status
- Auto power off, voice guidance, Bluetooth at power-on
- **10-band Equalizer** (31 Hz–16 kHz, ±10 dB) with presets: Flat, Bass Boost, Music, Movie, FPS, Vocal, Treble, plus Custom
- Picks up changes made with the buttons on the headset
- Launch at login

## Requirements
- macOS 14.2 or later (Apple Silicon or Intel)
- INZONE H9 II with its **USB transceiver, switch set to PC**
  - With the switch on OTHER, or when the headset is plugged in directly by USB-C, the control channel is not available.

## Install
1. Download `InzoneBar-1.0.0.dmg` from [Releases](../../releases) and drag **InzoneBar** into **Applications**.
2. The app is not notarized (no paid Apple Developer ID), so macOS blocks it on first launch:
   - Open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**, or
   - run `xattr -dr com.apple.quarantine /Applications/InzoneBar.app` in Terminal.
3. When you turn on the EQ, macOS asks for **System Audio Recording** permission. The app needs it to process audio.

## Equalizer notes
- It uses Core Audio process taps (macOS 14.2+). No audio driver to install.
- It only affects audio sent to **INZONE H9 II - Game**. Chat (Discord etc.) and other outputs are untouched. Set your system output to *INZONE H9 II - Game*.
- It adds a few ms of latency. Preamp drops automatically and a soft limiter prevents clipping.
- The presets are my own tuning, not copied from INZONE Hub.

## Not supported
- INZONE Hub's Spatial Sound, dynamic range and auto gain control. On Windows these run in Sony's audio driver, not in the headset.
- The "Bluetooth at power-on" setting reports a value of `2` on some units. Its meaning is unknown, so the app shows the raw value.

## Build from source
```sh
./build.sh            # build universal app and install to ~/Applications
./build.sh --package  # build build/InzoneBar-<version>.dmg
```
Debug logging: `INZONE_DEBUG=1 ~/Applications/InzoneBar.app/Contents/MacOS/InzoneBar`

## Credits & license
The headset protocol (Sony vendor HCI-over-HID, usage page 0xFF04, report ID 0x02) comes from [HeadsetControl](https://github.com/Sapd/HeadsetControl) (GPL-3.0). InzoneBar is licensed under **GPL-3.0** as well; see [LICENSE](LICENSE).

INZONE and Sony are trademarks of Sony Group Corporation. This project is not affiliated with or endorsed by Sony.

---

## ภาษาไทย

แอป menu bar บน macOS สำหรับหูฟัง **Sony INZONE H9 II** เพราะ INZONE Hub มีแค่บน Windows

**ทำอะไรได้:** ดูแบตเตอรี่, ปรับโหมดตัดเสียงรบกวน / เสียงรอบข้าง, sidetone, ตั้งปุ่ม NC, ปิดเครื่องอัตโนมัติ, voice guidance, **EQ 10 แบนด์** มี preset (Bass Boost, เพลง, หนัง, FPS ฯลฯ) และสลับภาษาไทย/อังกฤษได้ในเมนู

**ติดตั้ง:**
1. โหลด `InzoneBar-1.0.0.dmg` จากหน้า [Releases](../../releases) แล้วลาก InzoneBar ใส่ Applications
2. แอปยังไม่ได้ notarize กับ Apple เปิดครั้งแรกระบบจะไม่ยอมให้เปิด ให้ไปที่ **System Settings → Privacy & Security** แล้วกด **Open Anyway**
   หรือพิมพ์ใน Terminal: `xattr -dr com.apple.quarantine /Applications/InzoneBar.app`
3. ตั้งสวิตช์ที่ตัวรับ USB เป็น **PC** แล้วเลือก output เสียงเป็น **INZONE H9 II - Game**
4. ตอนเปิด EQ ครั้งแรก ระบบจะขอสิทธิ์ System Audio Recording ให้กดอนุญาต
