// 아이콘 원본(Resources/AppIcon.png, 꽉 찬 정사각형)을 맥 규격으로 다듬어 Resources/AppIcon.icns 를 만든다.
//   swift scripts/make-icon.swift
import AppKit
import SwiftUI

let source = NSImage(contentsOfFile: "Resources/AppIcon.png")!
let set = URL(fileURLWithPath: "build/AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    let cg = context.cgContext
    cg.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    // 1024 가운데 824만 쓰고 둘레는 비우는 것이 맥 아이콘 규격이다.
    let box = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = RoundedRectangle(cornerRadius: 185.4, style: .continuous).path(in: box).cgPath
    let scale = CGFloat(pixels) / 1024
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 20 * scale, color: CGColor(gray: 0, alpha: 0.3))
    cg.addPath(shape)
    cg.fillPath()
    cg.restoreGState()
    cg.addPath(shape)
    cg.clip()
    source.draw(in: box)
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: set.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: set.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"]
try tool.run()
tool.waitUntilExit()
print(tool.terminationStatus == 0 ? "✓ Resources/AppIcon.icns" : "✗ 실패")
