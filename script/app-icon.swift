#!/usr/bin/env swift
// Renders the Derby app icon (an original pinewood-derby car on a track) into
// App/Resources/Assets.xcassets/AppIcon.appiconset. Offline; CoreGraphics only.
// Run from anywhere: swift script/app-icon.swift

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func hex(_ value: UInt32) -> CGColor {
    CGColor(
        srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
        blue: CGFloat(value & 0xFF) / 255, alpha: 1)
}

let navy = hex(0x003B59), navyDeep = hex(0x00293E), navyLine = hex(0x1B5E80)
let orange = hex(0xF49322), sky = hex(0x4FA7C5), tan = hex(0xD8CCB7), green = hex(0x728E38)
let cream = hex(0xF3EBD8), ink = hex(0x0B2A3B)

func render(pixels: Int) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = CGFloat(pixels) / 1024
    ctx.scaleBy(x: s, y: s)
    ctx.setAllowsAntialiasing(true)
    ctx.interpolationQuality = .high

    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: space, colors: [navy, navyDeep] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(
        gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // Track: a tan ramp across the lower half with four lane stripes.
    ctx.saveGState()
    ctx.translateBy(x: 512, y: 380)
    ctx.rotate(by: -.pi / 18)
    ctx.setFillColor(tan)
    ctx.fill(CGRect(x: -700, y: -150, width: 1400, height: 300))
    let lanes = [orange, sky, tan, green]
    for (i, color) in lanes.enumerated() where i != 2 {
        ctx.setFillColor(color)
        ctx.fill(CGRect(x: -700, y: -150 + CGFloat(i) * 75 + 28, width: 1400, height: 18))
    }
    ctx.setFillColor(navyLine)
    for i in 1..<4 {
        ctx.fill(CGRect(x: -700, y: -150 + CGFloat(i) * 75 - 2, width: 1400, height: 4))
    }
    ctx.restoreGState()

    // Car, riding the ramp.
    ctx.saveGState()
    ctx.translateBy(x: 512, y: 560)
    ctx.rotate(by: -.pi / 18)
    let shell = CGMutablePath()
    shell.move(to: CGPoint(x: -300, y: -30))
    shell.addLine(to: CGPoint(x: -300, y: 40))
    shell.addCurve(to: CGPoint(x: -130, y: 75), control1: CGPoint(x: -300, y: 60), control2: CGPoint(x: -220, y: 70))
    shell.addLine(to: CGPoint(x: -50, y: 150))
    shell.addCurve(to: CGPoint(x: 90, y: 150), control1: CGPoint(x: -20, y: 170), control2: CGPoint(x: 60, y: 170))
    shell.addLine(to: CGPoint(x: 170, y: 75))
    shell.addCurve(to: CGPoint(x: 310, y: 20), control1: CGPoint(x: 260, y: 70), control2: CGPoint(x: 310, y: 55))
    shell.addLine(to: CGPoint(x: 310, y: -30))
    shell.closeSubpath()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 24, color: CGColor(gray: 0, alpha: 0.35))
    ctx.setFillColor(orange)
    ctx.addPath(shell)
    ctx.fillPath()
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    let window = CGMutablePath()
    window.move(to: CGPoint(x: -88, y: 84))
    window.addLine(to: CGPoint(x: -30, y: 138))
    window.addLine(to: CGPoint(x: 70, y: 138))
    window.addLine(to: CGPoint(x: 128, y: 84))
    window.closeSubpath()
    ctx.setFillColor(cream)
    ctx.addPath(window)
    ctx.fillPath()
    ctx.setFillColor(navyDeep)
    ctx.fill(CGRect(x: -20, y: -4, width: 140, height: 12))
    for x in [-170.0, 190.0] {
        ctx.setFillColor(ink)
        ctx.fillEllipse(in: CGRect(x: x - 62, y: -92, width: 124, height: 124))
        ctx.setFillColor(cream)
        ctx.fillEllipse(in: CGRect(x: x - 26, y: -56, width: 52, height: 52))
    }
    ctx.restoreGState()
    ctx.restoreGState()
    return ctx.makeImage()!
}

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let set = root.appending(path: "App/Resources/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
try Data(#"{ "info" : { "author" : "xcode", "version" : 1 } }"#.utf8).write(
    to: set.deletingLastPathComponent().appending(path: "Contents.json"))

var images: [String] = []
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        let destination = CGImageDestinationCreateWithURL(
            set.appending(path: name) as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, render(pixels: size * scale), nil)
        guard CGImageDestinationFinalize(destination) else { fatalError("could not write \(name)") }
        images.append(
            #"    { "filename" : "\#(name)", "idiom" : "mac", "scale" : "\#(scale)x", "size" : "\#(size)x\#(size)" }"#)
    }
}
let contents = "{\n  \"images\" : [\n" + images.joined(separator: ",\n")
    + "\n  ],\n  \"info\" : { \"author\" : \"xcode\", \"version\" : 1 }\n}\n"
try Data(contents.utf8).write(to: set.appending(path: "Contents.json"))
