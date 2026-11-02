$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
$projectRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$source=[Drawing.Image]::FromFile((Join-Path $projectRoot 'assets/images/club_logo.png'))
function Export-ClubIcon([string]$relative,[int]$size) {
  $target=[IO.Path]::GetFullPath((Join-Path $projectRoot $relative))
  if(-not $target.StartsWith($projectRoot+[IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)){throw 'Icon target outside project'}
  [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
  $bitmap=[Drawing.Bitmap]::new($size,$size)
  $graphics=[Drawing.Graphics]::FromImage($bitmap)
  try {
    $graphics.Clear([Drawing.Color]::White)
    $graphics.InterpolationMode=[Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $graphics.SmoothingMode=[Drawing.Drawing2D.SmoothingMode]::HighQuality
    $graphics.DrawImage($source,0,0,$size,$size)
    $bitmap.Save($target,[Drawing.Imaging.ImageFormat]::Png)
  } finally {$graphics.Dispose();$bitmap.Dispose()}
}
try {
  foreach($entry in @{mdpi=48;hdpi=72;xhdpi=96;xxhdpi=144;xxxhdpi=192}.GetEnumerator()) {
    Export-ClubIcon ('android/app/src/main/res/mipmap-'+$entry.Key+'/ic_launcher.png') $entry.Value
  }
  Export-ClubIcon 'web/favicon.png' 32
  foreach($size in @(192,512)){
    Export-ClubIcon ('web/icons/Icon-'+$size+'.png') $size
    Export-ClubIcon ('web/icons/Icon-maskable-'+$size+'.png') $size
  }
  $icons=Get-Content -LiteralPath (Join-Path $projectRoot 'ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json') -Encoding UTF8 -Raw | ConvertFrom-Json
  foreach($icon in $icons.images) {
    if($icon.filename) {
      $pixels=[int]([double]($icon.size.Split('x')[0])*[double]($icon.scale.TrimEnd('x')))
      Export-ClubIcon ('ios/Runner/Assets.xcassets/AppIcon.appiconset/'+$icon.filename) $pixels
    }
  }
  Write-Output 'Generated club launcher icons for Android, iOS and web.'
} finally {$source.Dispose()}