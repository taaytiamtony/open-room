#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Procedural Liquid-Glass macOS App Icon generator (1024x1024 -> .iconset)
// Zero external dependencies; uses native CoreGraphics / AppKit.

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output_dir>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1])
let iconsetURL = outputDir.appendingPathComponent("OpenRoom.iconset")
let dmgBgURL = outputDir.appendingPathComponent("dmg_background.png")

try? FileManager.default.removeItem(at: iconsetURL)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("Could not create CGContext")
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let inset = s * 0.085
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.225
    let squircle = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Drop shadow behind icon body
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.025), blur: s * 0.04, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.55))
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(red: 0.06, green: 0.07, blue: 0.11, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to squircle
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    // Deep obsidian base gradient
    let bgColors = [
        CGColor(red: 0.11, green: 0.12, blue: 0.18, alpha: 1.0),
        CGColor(red: 0.04, green: 0.05, blue: 0.09, alpha: 1.0)
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: s * 0.2, y: s), end: CGPoint(x: s * 0.8, y: 0), options: [])
    }

    // Luminous warm amber nebula glow (top-left)
    let amberColors = [
        CGColor(red: 1.0, green: 0.55, blue: 0.20, alpha: 0.62),
        CGColor(red: 1.0, green: 0.55, blue: 0.20, alpha: 0.0)
    ] as CFArray
    if let rad = CGGradient(colorsSpace: colorSpace, colors: amberColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            rad,
            startCenter: CGPoint(x: s * 0.30, y: s * 0.72),
            startRadius: 0,
            endCenter: CGPoint(x: s * 0.30, y: s * 0.72),
            endRadius: s * 0.45,
            options: []
        )
    }

    // Electric cyan glow (bottom-right)
    let cyanColors = [
        CGColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0.50),
        CGColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0.0)
    ] as CFArray
    if let rad = CGGradient(colorsSpace: colorSpace, colors: cyanColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            rad,
            startCenter: CGPoint(x: s * 0.74, y: s * 0.28),
            startRadius: 0,
            endCenter: CGPoint(x: s * 0.74, y: s * 0.28),
            endRadius: s * 0.44,
            options: []
        )
    }

    // Inner frosted glass card
    let cardInset = s * 0.21
    let cardRect = CGRect(x: cardInset, y: cardInset, width: s - cardInset * 2, height: s - cardInset * 2)
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cardRect.width * 0.24, cornerHeight: cardRect.width * 0.24, transform: nil)
    ctx.addPath(cardPath)
    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.09))
    ctx.fillPath()
    ctx.addPath(cardPath)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.28))
    ctx.setLineWidth(max(1.0, s * 0.008))
    ctx.strokePath()

    // Glowing audio waveform bars (5 liquid-glass equalizer pillars)
    let heights: [CGFloat] = [0.22, 0.42, 0.56, 0.36, 0.24]
    let barCount = heights.count
    let barWidth = s * 0.068
    let spacing = s * 0.036
    let totalW = CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * spacing
    let startX = (s - totalW) * 0.5

    for i in 0..<barCount {
        let h = s * heights[i]
        let x = startX + CGFloat(i) * (barWidth + spacing)
        let y = (s - h) * 0.5
        let barRect = CGRect(x: x, y: y, width: barWidth, height: h)
        let barPath = CGPath(roundedRect: barRect, cornerWidth: barWidth * 0.5, cornerHeight: barWidth * 0.5, transform: nil)

        ctx.saveGState()
        ctx.addPath(barPath)
        ctx.clip()

        let t = CGFloat(i) / CGFloat(barCount - 1)
        let topCol = CGColor(red: 1.0 - 0.65 * t, green: 0.55 + 0.22 * t, blue: 0.20 + 0.77 * t, alpha: 1.0)
        let botCol = CGColor(red: 0.93 - 0.55 * t, green: 0.28 + 0.48 * t, blue: 0.60 + 0.35 * t, alpha: 0.92)
        if let barGrad = CGGradient(colorsSpace: colorSpace, colors: [topCol, botCol] as CFArray, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(barGrad, start: CGPoint(x: x, y: y + h), end: CGPoint(x: x, y: y), options: [])
        }
        ctx.restoreGState()

        ctx.addPath(barPath)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.42))
        ctx.setLineWidth(max(0.75, s * 0.005))
        ctx.strokePath()
    }

    // Specular glass top sheen
    let sheenColors = [
        CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.26),
        CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.0)
    ] as CFArray
    if let sheenGrad = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(sheenGrad, start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: rect.midY), options: [])
    }

    ctx.restoreGState()

    // Outer 1px glass rim
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.26))
    ctx.setLineWidth(max(1.0, s * 0.010))
    ctx.strokePath()

    guard let cgImg = ctx.makeImage() else { fatalError("Failed to make CGImage") }
    let rep = NSBitmapImageRep(cgImage: cgImg)
    guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("Failed PNG encode") }
    return png
}

func renderDmgBackground() -> Data {
    let w = 640
    let h = 400
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { fatalError("BG CGContext failed") }

    let bgColors = [
        CGColor(red: 0.06, green: 0.07, blue: 0.11, alpha: 1.0),
        CGColor(red: 0.03, green: 0.04, blue: 0.07, alpha: 1.0)
    ] as CFArray
    if let g = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: CGFloat(h)), end: CGPoint(x: CGFloat(w), y: 0), options: [])
    }

    // Subtle amber & cyan radial glows
    let amber = [CGColor(red: 1.0, green: 0.55, blue: 0.2, alpha: 0.22), CGColor(red: 1.0, green: 0.55, blue: 0.2, alpha: 0)] as CFArray
    if let rad = CGGradient(colorsSpace: colorSpace, colors: amber, locations: [0, 1]) {
        ctx.drawRadialGradient(rad, startCenter: CGPoint(x: 170, y: 210), startRadius: 0, endCenter: CGPoint(x: 170, y: 210), endRadius: 210, options: [])
    }
    let cyan = [CGColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0.18), CGColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0)] as CFArray
    if let rad = CGGradient(colorsSpace: colorSpace, colors: cyan, locations: [0, 1]) {
        ctx.drawRadialGradient(rad, startCenter: CGPoint(x: 470, y: 210), startRadius: 0, endCenter: CGPoint(x: 470, y: 210), endRadius: 210, options: [])
    }

    // Center drag-to-Applications arrow
    ctx.setStrokeColor(CGColor(red: 1.0, green: 0.55, blue: 0.20, alpha: 0.85))
    ctx.setLineWidth(4.0)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.move(to: CGPoint(x: 275, y: 205))
    ctx.addLine(to: CGPoint(x: 365, y: 205))
    ctx.move(to: CGPoint(x: 345, y: 223))
    ctx.addLine(to: CGPoint(x: 365, y: 205))
    ctx.addLine(to: CGPoint(x: 345, y: 187))
    ctx.strokePath()

    guard let cgImg = ctx.makeImage() else { fatalError("BG image failed") }
    let rep = NSBitmapImageRep(cgImage: cgImg)
    return rep.representation(using: .png, properties: [:])!
}

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in sizes {
    let data = renderIcon(size: px)
    try data.write(to: iconsetURL.appendingPathComponent(filename))
}

try renderDmgBackground().write(to: dmgBgURL)
print("Generated OpenRoom.iconset and dmg_background.png in \(outputDir.path)")
