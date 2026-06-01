#!/usr/bin/env swift
// 生成 1024x1024 占位 app 图标：圆角矩形渐变背景 + "PDF" 文字
// 用法：./scripts/make-placeholder-icon.swift > assets/icon-1024.png
import AppKit
import Foundation

let size = NSSize(width: 1024, height: 1024)
let img = NSImage(size: size)
img.lockFocus()

let ctx = NSGraphicsContext.current!.cgContext

// 圆角矩形背景（深蓝 → 紫 渐变，模仿现代 macOS app 图标风格）
let rect = NSRect(origin: .zero, size: size)
let path = NSBezierPath(roundedRect: rect, xRadius: 224, yRadius: 224)
path.addClip()

let colors = [
    NSColor(red: 0.20, green: 0.30, blue: 0.85, alpha: 1.0).cgColor,
    NSColor(red: 0.55, green: 0.25, blue: 0.85, alpha: 1.0).cgColor
] as CFArray
let space = CGColorSpaceCreateDeviceRGB()
let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1])!
ctx.drawLinearGradient(
    gradient,
    start: CGPoint(x: 0, y: 1024),
    end: CGPoint(x: 1024, y: 0),
    options: []
)

// 白色 "PDF" 文字 + 下方一条标线（暗示批注）
let attr: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 360, weight: .heavy),
    .foregroundColor: NSColor.white,
]
let text = "PDF"
let asize = (text as NSString).size(withAttributes: attr)
let p = NSPoint(x: (size.width - asize.width) / 2, y: (size.height - asize.height) / 2 + 30)

// 黄色下划线（批注的视觉暗示）— 先画底层
let lineRect = NSRect(x: p.x, y: p.y - 30, width: asize.width, height: 28)
NSColor.systemYellow.withAlphaComponent(0.85).setFill()
NSBezierPath(roundedRect: lineRect, xRadius: 14, yRadius: 14).fill()

(text as NSString).draw(at: p, withAttributes: attr)

img.unlockFocus()

// 输出 PNG 到 stdout
guard let tiff = img.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("✗ PNG encode failed\n".data(using: .utf8)!)
    exit(1)
}
FileHandle.standardOutput.write(png)
