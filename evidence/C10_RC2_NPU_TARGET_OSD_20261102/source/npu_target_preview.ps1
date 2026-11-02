param(
 [string]$Output='A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/npu_target_osd_20261102_r1'
)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
$inputPath=Join-Path $Output 'target_input.png'
$overlayPath=Join-Path $Output 'expected_overlay.png'
if((Test-Path -LiteralPath $inputPath) -or (Test-Path -LiteralPath $overlayPath)){throw 'Never overwrite a preview'}
$words=[IO.File]::ReadAllBytes((Join-Path $Output 'expanded_words.bin'))
if($words.Length -ne 3686400){throw 'Wrong expanded frame length'}
$post=(Get-Content -LiteralPath (Join-Path $Output 'POST_REFERENCE.json') -Encoding UTF8 -Raw | ConvertFrom-Json).target
$bitmap=[Drawing.Bitmap]::new(1280,720,[Drawing.Imaging.PixelFormat]::Format32bppRgb)
try {
 $rect=[Drawing.Rectangle]::new(0,0,1280,720)
 $bits=$bitmap.LockBits($rect,[Drawing.Imaging.ImageLockMode]::WriteOnly,[Drawing.Imaging.PixelFormat]::Format32bppRgb)
 try {
  if($bits.Stride -ne 5120){throw 'Unexpected bitmap stride'}
  [Runtime.InteropServices.Marshal]::Copy($words,0,$bits.Scan0,$words.Length)
 } finally {$bitmap.UnlockBits($bits)}
 $bitmap.Save($inputPath,[Drawing.Imaging.ImageFormat]::Png)
 $graphics=[Drawing.Graphics]::FromImage($bitmap)
 $brush=[Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(32,255,64))
 try {
  foreach($box in $post.detections){
   $left=[int]$box.x1*2;$right=[int]$box.x2*2
   $top=[Math]::Max(0,[Math]::Min(720,([int]$box.y1-140)*2))
   $bottom=[Math]::Max(0,[Math]::Min(720,([int]$box.y2-140)*2))
   $graphics.FillRectangle($brush,$left,$top,$right-$left,2)
   $graphics.FillRectangle($brush,$left,$bottom-2,$right-$left,2)
   $graphics.FillRectangle($brush,$left,$top,2,$bottom-$top)
   $graphics.FillRectangle($brush,$right-2,$top,2,$bottom-$top)
  }
 } finally {$brush.Dispose();$graphics.Dispose()}
 $bitmap.Save($overlayPath,[Drawing.Imaging.ImageFormat]::Png)
} finally {$bitmap.Dispose()}
Get-Item -LiteralPath $inputPath,$overlayPath | Select-Object Name,Length
