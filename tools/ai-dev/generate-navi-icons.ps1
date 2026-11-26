param([string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path)

# Generate authentic Ocarina-of-Time Navi app icon & brand mark assets:
# radiant pure-white light orb with soft periwinkle-cyan bloom and tall,
# slender pearlescent fairy wings tilted playfully in 3/4 view.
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

function Draw-TallNaviWing(
  [System.Drawing.Graphics]$g,
  [float]$px, [float]$py,
  [float]$len, [float]$breadth,
  [float]$angleDeg,
  [bool]$onDarkTile
) {
  $state = $g.Save()
  $g.TranslateTransform($px, $py)
  $g.RotateTransform($angleDeg)

  $path = [System.Drawing.Drawing2D.GraphicsPath]::new()
  $path.AddBezier(
    0.0, 0.0,
    [float]($len * 0.28), [float](-$breadth * 0.68),
    [float]($len * 0.78), [float](-$breadth * 0.95),
    $len, [float](-$breadth * 0.08)
  )
  $path.AddBezier(
    $len, [float](-$breadth * 0.08),
    [float]($len * 0.96), [float]($breadth * 0.68),
    [float]($len * 0.45), [float]($breadth * 0.62),
    0.0, 0.0
  )
  $path.CloseFigure()

  $grad = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
    [System.Drawing.PointF]::new(0, 0),
    [System.Drawing.PointF]::new($len, 0),
    [System.Drawing.Color]::FromArgb($(if ($onDarkTile) { 235 } else { 248 }), 255, 255, 255),
    [System.Drawing.Color]::FromArgb($(if ($onDarkTile) { 155 } else { 205 }), 186, 224, 255)
  )
  $g.FillPath($grad, $path)

  $rimColor = if ($onDarkTile) {
    [System.Drawing.Color]::FromArgb(165, 255, 255, 255)
  } else {
    [System.Drawing.Color]::FromArgb(160, 79, 134, 247)
  }
  $pen = [System.Drawing.Pen]::new($rimColor, [float]([Math]::Max(1.8, $breadth * 0.08)))
  $pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
  $g.DrawPath($pen, $path)

  $pen.Dispose(); $grad.Dispose(); $path.Dispose()
  $g.Restore($state)
}

function Draw-GlowDot([System.Drawing.Graphics]$g, [float]$cx, [float]$cy, [float]$r, [System.Drawing.Color]$outer, [System.Drawing.Color]$inner) {
  $p = [System.Drawing.Drawing2D.GraphicsPath]::new()
  $p.AddEllipse([float]($cx - $r), [float]($cy - $r), [float]($r * 2), [float]($r * 2))
  $b = [System.Drawing.Drawing2D.PathGradientBrush]::new($p)
  $b.CenterColor = $inner
  $b.SurroundColors = @($outer)
  $g.FillPath($b, $p)
  $b.Dispose(); $p.Dispose()
}

function Render-NaviBitmap([int]$size, [bool]$withTile) {
  $bmp = [System.Drawing.Bitmap]::new($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $g.Clear([System.Drawing.Color]::Transparent)
  $g.ScaleTransform([float]($size / 256.0), [float]($size / 256.0))

  if ($withTile) {
    $tilePath = New-RoundedRectPath 8 8 240 240 56
    $tileBrush = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
      [System.Drawing.PointF]::new(0, 8),
      [System.Drawing.PointF]::new(256, 248),
      [System.Drawing.Color]::FromArgb(255, 13, 18, 36),
      [System.Drawing.Color]::FromArgb(255, 25, 34, 68)
    )
    $g.FillPath($tileBrush, $tilePath)

    $g.SetClip($tilePath)
    $auraPath = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $auraPath.AddEllipse(8, 22, 240, 240)
    $auraBrush = [System.Drawing.Drawing2D.PathGradientBrush]::new($auraPath)
    $auraBrush.CenterColor = [System.Drawing.Color]::FromArgb(175, 130, 198, 255)
    $auraBrush.SurroundColors = @([System.Drawing.Color]::FromArgb(0, 99, 102, 241))
    $g.FillPath($auraBrush, $auraPath)
    $g.ResetClip()

    $borderPen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(80, 165, 216, 255), 3.5)
    $g.DrawPath($borderPen, $tilePath)
    $borderPen.Dispose(); $auraBrush.Dispose(); $auraPath.Dispose(); $tileBrush.Dispose(); $tilePath.Dispose()
  } else {
    # Soft periwinkle glow aura so white Navi pops cleanly on both light & dark UI!
    $auraPath = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $auraPath.AddEllipse(14, 24, 228, 228)
    $auraBrush = [System.Drawing.Drawing2D.PathGradientBrush]::new($auraPath)
    $auraBrush.CenterColor = [System.Drawing.Color]::FromArgb(165, 96, 165, 250)
    $auraBrush.SurroundColors = @([System.Drawing.Color]::FromArgb(0, 99, 102, 241))
    $g.FillPath($auraBrush, $auraPath)
    $auraBrush.Dispose(); $auraPath.Dispose()
  }

  # Slight adorable 3/4 tilt just like Ocarina of Time Navi!
  $bodyState = $g.Save()
  $g.TranslateTransform(128.0, 146.0)
  $g.RotateTransform(-6.0)

  $orbR = if ($withTile) { 43.0 } else { 47.0 }
  $wingScale = if ($withTile) { 1.0 } else { 1.06 }

  # Tall, slender upper wings pointing steeply up in a V (slight 3D asymmetry: left broader, right sleeker)
  Draw-TallNaviWing $g ([float](-$orbR * 0.34)) ([float](-$orbR * 0.36)) ([float](102 * $wingScale)) ([float](38 * $wingScale)) -117.0 $withTile
  Draw-TallNaviWing $g ([float]($orbR * 0.34)) ([float](-$orbR * 0.36)) ([float](100 * $wingScale)) ([float](28 * $wingScale)) -62.0 $withTile

  # Dainty small lower wings
  Draw-TallNaviWing $g ([float](-$orbR * 0.32)) ([float]($orbR * 0.38)) ([float](50 * $wingScale)) ([float](22 * $wingScale)) 118.0 $withTile
  Draw-TallNaviWing $g ([float]($orbR * 0.32)) ([float]($orbR * 0.38)) ([float](46 * $wingScale)) ([float](17 * $wingScale)) 64.0 $withTile

  # Feathered luminous bloom right around the orb
  $bloomR = [float]($orbR * 1.55)
  $bloomPath = [System.Drawing.Drawing2D.GraphicsPath]::new()
  $bloomPath.AddEllipse(-$bloomR, -$bloomR, [float]($bloomR * 2), [float]($bloomR * 2))
  $bloomBrush = [System.Drawing.Drawing2D.PathGradientBrush]::new($bloomPath)
  $bloomBrush.CenterColor = [System.Drawing.Color]::FromArgb($(if ($withTile) { 215 } else { 185 }), 165, 224, 255)
  $bloomBrush.SurroundColors = @([System.Drawing.Color]::FromArgb(0, 96, 165, 250))
  $g.FillPath($bloomBrush, $bloomPath)

  # Radiant pure-white pearl fairy orb core (soft feathered periwinkle rim, NO harsh outline!)
  $corePath = [System.Drawing.Drawing2D.GraphicsPath]::new()
  $corePath.AddEllipse(-$orbR, -$orbR, [float]($orbR * 2), [float]($orbR * 2))
  $coreBrush = [System.Drawing.Drawing2D.PathGradientBrush]::new($corePath)
  $coreBrush.CenterPoint = [System.Drawing.PointF]::new([float](-$orbR * 0.12), [float](-$orbR * 0.14))
  $blend = [System.Drawing.Drawing2D.ColorBlend]::new(4)
  $blend.Positions = [float[]]@(0.0, 0.25, 0.58, 1.0)
  if ($withTile) {
    $blend.Colors = [System.Drawing.Color[]]@(
      [System.Drawing.Color]::FromArgb(245, 165, 216, 255),
      [System.Drawing.Color]::FromArgb(255, 232, 246, 255),
      [System.Drawing.Color]::FromArgb(255, 255, 255, 255),
      [System.Drawing.Color]::FromArgb(255, 255, 255, 255)
    )
  } else {
    $blend.Colors = [System.Drawing.Color[]]@(
      [System.Drawing.Color]::FromArgb(255, 96, 165, 250),
      [System.Drawing.Color]::FromArgb(255, 200, 234, 255),
      [System.Drawing.Color]::FromArgb(255, 255, 255, 255),
      [System.Drawing.Color]::FromArgb(255, 255, 255, 255)
    )
  }
  $coreBrush.InterpolationColors = $blend
  $g.FillPath($coreBrush, $corePath)

  $coreBrush.Dispose(); $corePath.Dispose(); $bloomBrush.Dispose(); $bloomPath.Dispose()
  $g.Restore($bodyState)

  # Delicate glowing fairy dust specks
  $dustOuter = [System.Drawing.Color]::FromArgb(0, 125, 211, 252)
  $dustInner = if ($withTile) { [System.Drawing.Color]::FromArgb(235, 255, 255, 255) } else { [System.Drawing.Color]::FromArgb(235, 59, 130, 246) }
  Draw-GlowDot $g 48 64 11 $dustOuter $dustInner
  Draw-GlowDot $g 208 188 9 $dustOuter $dustInner
  Draw-GlowDot $g 204 58 7 $dustOuter $dustInner

  $g.Dispose()
  return $bmp
}

function Write-Ico([string]$outPath, [int[]]$sizes, [bool]$withTile, [string]$savePngPath = $null, [int]$savePngSize = 256) {
  $images = [System.Collections.Generic.List[byte[]]]::new()
  foreach ($s in $sizes) {
    $bmp = Render-NaviBitmap $s $withTile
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

Write-Ico `
  -outPath (Join-Path $Root 'windows/runner/resources/app_icon.ico') `
  -sizes @(16, 24, 32, 48, 64, 128, 256) `
  -withTile $true `
  -savePngPath (Join-Path $Root 'assets/app_icon.png') `
  -savePngSize 256

Write-Ico `
  -outPath (Join-Path $Root 'windows/runner/resources/window_icon.ico') `
  -sizes @(16, 20, 24, 32, 48, 64) `
  -withTile $false

$brandBmp = Render-NaviBitmap 128 $false
$brandBmp.Save((Join-Path $Root 'assets/todorbit_brand_mark.png'), [System.Drawing.Imaging.ImageFormat]::Png)
$brandBmp.Dispose()

Write-Host 'Generated ethereal OoT Navi icons successfully.' -ForegroundColor Green
