param(
  [Parameter(Mandatory = $true)]
  [string]$SourceImage,
  [string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function New-RoundedRectPath([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
  $p = [System.Drawing.Drawing2D.GraphicsPath]::new()
  $d = $r * 2
  $p.AddArc($x, $y, $d, $d, 180, 90)
  $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
  $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
  $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
  $p.CloseFigure()
  return $p
}

$src = [System.Drawing.Bitmap]::new($SourceImage)
try {
  # Find tight non-transparent bounding box (alpha > 8)
  $minX = $src.Width; $minY = $src.Height; $maxX = 0; $maxY = 0
  for ($y = 0; $y -lt $src.Height; $y++) {
    for ($x = 0; $x -lt $src.Width; $x++) {
      $px = $src.GetPixel($x, $y)
      if ($px.A -gt 8) {
        if ($x -lt $minX) { $minX = $x }
        if ($y -lt $minY) { $minY = $y }
        if ($x -gt $maxX) { $maxX = $x }
        if ($y -gt $maxY) { $maxY = $y }
      }
    }
  }
  $cropW = [Math]::Max(1, $maxX - $minX + 1)
  $cropH = [Math]::Max(1, $maxY - $minY + 1)
  $cropRect = [System.Drawing.Rectangle]::new($minX, $minY, $cropW, $cropH)
  Write-Host "Source: $($src.Width)x$($src.Height) -> Cropped: ${cropW}x${cropH} at ($minX,$minY)"

  # 1. Save clean square HD sprite assets/navi_fairy.png (512x512 transparent)
  $spriteSize = 512
  $sprite = [System.Drawing.Bitmap]::new($spriteSize, $spriteSize, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $sg = [System.Drawing.Graphics]::FromImage($sprite)
  $sg.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
  $sg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $sg.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $sg.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
  $sg.Clear([System.Drawing.Color]::Transparent)

  $pad = 24.0
  $avail = $spriteSize - $pad * 2
  $scale = [Math]::Min($avail / $cropW, $avail / $cropH)
  $dw = [float]($cropW * $scale)
  $dh = [float]($cropH * $scale)
  $dx = [float](($spriteSize - $dw) / 2.0)
  $dy = [float](($spriteSize - $dh) / 2.0)
  $sg.DrawImage($src, [System.Drawing.RectangleF]::new($dx, $dy, $dw, $dh), $cropRect, [System.Drawing.GraphicsUnit]::Pixel)
  $sg.Dispose()

  $spritePath = Join-Path $Root 'assets/navi_fairy.png'
  $sprite.Save($spritePath, [System.Drawing.Imaging.ImageFormat]::Png)

  function Render-IconTile([int]$size, [bool]$circleBadge) {
    $bmp = [System.Drawing.Bitmap]::new($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
    $g.Clear([System.Drawing.Color]::Transparent)
    $g.ScaleTransform([float]($size / 256.0), [float]($size / 256.0))

    $shapePath = if ($circleBadge) {
      $cp = [System.Drawing.Drawing2D.GraphicsPath]::new()
      $cp.AddEllipse(6, 6, 244, 244)
      $cp
    } else {
      New-RoundedRectPath 8 8 240 240 56
    }

    # Deep twilight indigo-violet backdrop so the pure-white & iridescent fairy glows vividly
    $bgBrush = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
      [System.Drawing.PointF]::new(0, 8),
      [System.Drawing.PointF]::new(256, 248),
      [System.Drawing.Color]::FromArgb(255, 18, 22, 46),
      [System.Drawing.Color]::FromArgb(255, 36, 28, 68)
    )
    $g.FillPath($bgBrush, $shapePath)

    $g.SetClip($shapePath)
    # Soft pastel pink-violet + sky-blue radial aura behind Navi matching her wings & halo
    $auraPath = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $auraPath.AddEllipse(12, 18, 232, 232)
    $auraBrush = [System.Drawing.Drawing2D.PathGradientBrush]::new($auraPath)
    $auraBrush.CenterColor = [System.Drawing.Color]::FromArgb(140, 216, 160, 255)
    $auraBrush.SurroundColors = @([System.Drawing.Color]::FromArgb(0, 79, 124, 255))
    $g.FillPath($auraBrush, $auraPath)

    # Draw HD cropped Navi centered cleanly inside the badge
    $inset = if ($circleBadge) { 20.0 } else { 22.0 }
    $box = 256.0 - $inset * 2
    $s = [Math]::Min($box / $cropW, $box / $cropH)
    $w = [float]($cropW * $s)
    $h = [float]($cropH * $s)
    $x = [float]((256.0 - $w) / 2.0)
    $y = [float]((256.0 - $h) / 2.0)
    $g.DrawImage($src, [System.Drawing.RectangleF]::new($x, $y, $w, $h), $cropRect, [System.Drawing.GraphicsUnit]::Pixel)
    $g.ResetClip()

    # Subtle iridescent rim highlight
    $rimPen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(105, 224, 200, 255), 4.0)
    $g.DrawPath($rimPen, $shapePath)

    $rimPen.Dispose(); $auraBrush.Dispose(); $auraPath.Dispose(); $bgBrush.Dispose(); $shapePath.Dispose()
    $g.Dispose()
    return $bmp
  }

  function Write-Ico([string]$outPath, [int[]]$sizes, [bool]$circleBadge, [string]$savePngPath = $null, [int]$savePngSize = 256) {
    $images = [System.Collections.Generic.List[byte[]]]::new()
    foreach ($s in $sizes) {
      $bmp = Render-IconTile $s $circleBadge
      $ms = [System.IO.MemoryStream]::new()
      $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
      $bytes = $ms.ToArray()
      $images.Add($bytes)
      if ($savePngPath -and $s -eq $savePngSize) {
        [System.IO.File]::WriteAllBytes($savePngPath, $bytes)
      }
      $ms.Dispose(); $bmp.Dispose()
    }
    $fs = [System.IO.File]::Create($outPath)
    $writer = [System.IO.BinaryWriter]::new($fs)
    $writer.Write([uint16]0); $writer.Write([uint16]1); $writer.Write([uint16]$sizes.Count)
    $offset = 6 + 16 * $sizes.Count
    for ($i = 0; $i -lt $sizes.Count; $i++) {
      $b = if ($sizes[$i] -eq 256) { 0 } else { $sizes[$i] }
      $writer.Write([byte]$b); $writer.Write([byte]$b)
      $writer.Write([byte]0); $writer.Write([byte]0)
      $writer.Write([uint16]1); $writer.Write([uint16]32)
      $writer.Write([uint32]$images[$i].Length)
      $writer.Write([uint32]$offset)
      $offset += $images[$i].Length
    }
    foreach ($bytes in $images) { $writer.Write($bytes) }
    $writer.Dispose()
  }

  # 2. Primary EXE & taskbar app_icon.ico + assets/app_icon.png (rounded squircle)
  Write-Ico `
    -outPath (Join-Path $Root 'windows/runner/resources/app_icon.ico') `
    -sizes @(16, 24, 32, 48, 64, 128, 256) `
    -circleBadge $false `
    -savePngPath (Join-Path $Root 'assets/app_icon.png') `
    -savePngSize 256

  # 3. Titlebar window_icon.ico (circular midnight-aurora badge so white fairy reads on light/dark titlebars)
  Write-Ico `
    -outPath (Join-Path $Root 'windows/runner/resources/window_icon.ico') `
    -sizes @(16, 20, 24, 32, 48, 64) `
    -circleBadge $true

  # 4. Sidebar top-left BrandMark (128x128 circular midnight-aurora badge)
  $brandBmp = Render-IconTile 128 $true
  $brandBmp.Save((Join-Path $Root 'assets/todorbit_brand_mark.png'), [System.Drawing.Imaging.ImageFormat]::Png)
  $brandBmp.Dispose()
  $sprite.Dispose()

  Write-Host 'Imported HD Navi sprite and generated all TodoNavi icons successfully.' -ForegroundColor Green
} finally {
  $src.Dispose()
}
