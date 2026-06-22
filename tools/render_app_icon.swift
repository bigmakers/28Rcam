#!/usr/bin/env swift
// 28Rcam app icon renderer — 28mm prime lens theme (Ricoh GR風).
// Generates a 1024x1024 opaque PNG. Usage: swift tools/render_app_icon.swift (from repo root)

import AppKit
import CoreGraphics
import CoreText
import Foundation

let size: CGFloat = 1024
let outDir = "28Rcam/Assets.xcassets/AppIcon.appiconset"
let outPath = "\(outDir)/icon1024.png"

func color(_ hex: UInt32, _ alpha: CGFloat = 1.0) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}
let cs = CGColorSpace(name: CGColorSpace.sRGB)!

guard let ctx = CGContext(data: nil, width: Int(size), height: Int(size),
                          bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
    fatalError("ctx")
}
// top-left origin helpers
func cgY(_ y: CGFloat) -> CGFloat { size - y }
func center(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGRect {
    CGRect(x: x - r, y: cgY(y) - r, width: r * 2, height: r * 2)
}
let cx: CGFloat = 512, cy: CGFloat = 512

// 1. 背景: 寒色チャコールのグラデ
do {
    let g = CGGradient(colorsSpace: cs, colors: [color(0x1B2230), color(0x070A10)] as CFArray,
                       locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: size), end: CGPoint(x: 0, y: 0), options: [])
}

// 2. レンズ硝子: 寒色ラジアルグラデ
do {
    ctx.saveGState()
    ctx.addEllipse(in: center(cx, cy, 300))
    ctx.clip()
    let g = CGGradient(colorsSpace: cs,
                       colors: [color(0x33619F), color(0x15294A), color(0x0A1422)] as CFArray,
                       locations: [0, 0.55, 1])!
    ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx - 70, y: cgY(cy - 70)), startRadius: 0,
                           endCenter: CGPoint(x: cx, y: cgY(cy)), endRadius: 320,
                           options: [.drawsAfterEndLocation])
    ctx.restoreGState()
}

// 3. 絞り羽根(八角形)を硝子内に薄く描く
do {
    let blades = 8
    let r: CGFloat = 250
    ctx.saveGState()
    ctx.setStrokeColor(color(0xCBD8EA, 0.22))
    ctx.setLineWidth(6)
    ctx.setLineJoin(.round)
    var pts: [CGPoint] = []
    for i in 0..<blades {
        let a = Double(i) / Double(blades) * 2 * Double.pi - Double.pi / 8
        pts.append(CGPoint(x: cx + r * CGFloat(cos(a)), y: cgY(cy + r * CGFloat(sin(a)))))
    }
    ctx.addLines(between: pts + [pts[0]])
    ctx.strokePath()
    // 羽根の稜線(中心からややオフセットした接線)
    ctx.setStrokeColor(color(0xCBD8EA, 0.12))
    ctx.setLineWidth(4)
    for i in 0..<blades {
        ctx.move(to: pts[i])
        ctx.addLine(to: pts[(i + 2) % blades])
    }
    ctx.strokePath()
    ctx.restoreGState()
}

// 4. ハイライト(左上の反射)
do {
    ctx.saveGState()
    ctx.translateBy(x: cx - 95, y: cgY(cy - 95))
    ctx.rotate(by: 35 * .pi / 180)
    ctx.setFillColor(color(0xFFFFFF, 0.20))
    ctx.fillEllipse(in: CGRect(x: -95, y: -55, width: 190, height: 110))
    ctx.restoreGState()
}

// 5. レンズ鏡筒リング(外側)
ctx.setStrokeColor(color(0xD2DCEA, 0.92))
ctx.setLineWidth(20)
ctx.strokeEllipse(in: center(cx, cy, 312))
ctx.setStrokeColor(color(0x8392A8, 0.5))
ctx.setLineWidth(6)
ctx.strokeEllipse(in: center(cx, cy, 286))

// 6. テキスト描画ヘルパー(Core Text, 中央寄せ)
func drawText(_ s: String, weight: NSFont.Weight, fontSize: CGFloat, color cgc: CGColor,
              centerX: CGFloat, centerYTop: CGFloat, tracking: CGFloat = 0) {
    let nsFont = NSFont.systemFont(ofSize: fontSize, weight: weight)
    var attrs: [NSAttributedString.Key: Any] = [.font: nsFont, .foregroundColor: cgc]
    if tracking != 0 { attrs[.kern] = tracking }
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attrs))
    let b = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
    let x = centerX - b.width / 2 - b.minX
    let y = cgY(centerYTop) - b.height / 2 - b.minY
    ctx.saveGState()
    ctx.textMatrix = .identity
    ctx.textPosition = CGPoint(x: x, y: y)
    CTLineDraw(line, ctx)
    ctx.restoreGState()
}

// 7. 大きな "28"
drawText("28", weight: .heavy, fontSize: 360, color: color(0xF4F8FF), centerX: cx, centerYTop: 470)
// "mm"
drawText("mm", weight: .semibold, fontSize: 120, color: color(0xCAD6E6), centerX: cx, centerYTop: 690)
// 小さな "f2.8~"
drawText("f2.8~", weight: .medium, fontSize: 58, color: color(0x9FB0C6), centerX: cx, centerYTop: 778, tracking: 2)

// 8. 出力
guard let image = ctx.makeImage() else { fatalError("makeImage") }
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
guard let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath) as CFURL,
                                                 "public.png" as CFString, 1, nil) else {
    fatalError("dest")
}
CGImageDestinationAddImage(dest, image, nil)
if CGImageDestinationFinalize(dest) { print("Wrote \(outPath)") } else { fatalError("finalize") }
