# QSL Organizer - worker OCR con il motore integrato in Windows 10/11 (Windows.Media.Ocr)
# Comandi su stdin, una riga ciascuno (separati da TAB):
#   OCR <path> <rotazione 0|90|180|270> <pagina> <pdf 0|1>
#   RENDER <path> <png di uscita> <pdf 0|1>
# Risposta: una riga JSON su stdout.
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
[Console]::InputEncoding = $utf8
[Console]::OutputEncoding = $utf8

Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapEncoder, Windows.Graphics, ContentType = WindowsRuntime]
$null = [Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType = WindowsRuntime]
$null = [Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]

$methods = [System.WindowsRuntimeSystemExtensions].GetMethods()
$asTaskOp = ($methods | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
$asTaskAct = ($methods | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction' })[0]

function Await($op, [Type]$t) {
    $task = $asTaskOp.MakeGenericMethod($t).Invoke($null, @($op))
    $null = $task.Wait(-1)
    return $task.Result
}
function AwaitAction($act) {
    $task = $asTaskAct.Invoke($null, @($act))
    $null = $task.Wait(-1)
}

$engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
if ($null -eq $engine) {
    $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage((New-Object Windows.Globalization.Language 'en-US'))
}
$maxDim = [Math]::Min([Windows.Media.Ocr.OcrEngine]::MaxImageDimension, 3000)

function Open-Stream([string]$path) {
    $file = Await ([Windows.Storage.StorageFile]::GetFileFromPathAsync($path)) ([Windows.Storage.StorageFile])
    return Await ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
}

# Restituisce un BitmapDecoder per l'immagine o per la pagina del PDF (renderizzata)
function Get-Decoder([string]$path, [int]$page, [bool]$isPdf) {
    $stream = Open-Stream $path
    if ($isPdf) {
        $pdf = Await ([Windows.Data.Pdf.PdfDocument]::LoadFromStreamAsync($stream)) ([Windows.Data.Pdf.PdfDocument])
        $script:pages = [int]$pdf.PageCount
        if ($page -ge $pdf.PageCount) { $page = 0 }
        $p = $pdf.GetPage([uint32]$page)
        $opts = New-Object Windows.Data.Pdf.PdfPageRenderOptions
        $w = $p.Size.Width; $h = $p.Size.Height
        $scale = 2400 / [Math]::Max([Math]::Max($w, $h), 1)
        $opts.DestinationWidth = [uint32]([Math]::Round($w * $scale))
        $opts.DestinationHeight = [uint32]([Math]::Round($h * $scale))
        $mem = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream
        AwaitAction ($p.RenderToStreamAsync($mem, $opts))
        $mem.Seek(0)
        return Await ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($mem)) ([Windows.Graphics.Imaging.BitmapDecoder])
    }
    $script:pages = 1
    return Await ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
}

function Get-Bitmap($dec, [int]$rot, [int]$limit) {
    $w = [double]$dec.OrientedPixelWidth; $h = [double]$dec.OrientedPixelHeight
    $scale = [Math]::Min(1.0, $limit / [Math]::Max($w, $h))
    $tr = New-Object Windows.Graphics.Imaging.BitmapTransform
    $tr.ScaledWidth = [uint32][Math]::Max(1, [Math]::Round($dec.PixelWidth * $scale))
    $tr.ScaledHeight = [uint32][Math]::Max(1, [Math]::Round($dec.PixelHeight * $scale))
    $tr.InterpolationMode = [Windows.Graphics.Imaging.BitmapInterpolationMode]::Fant
    switch ($rot) {
        90  { $tr.Rotation = [Windows.Graphics.Imaging.BitmapRotation]::Clockwise90Degrees }
        180 { $tr.Rotation = [Windows.Graphics.Imaging.BitmapRotation]::Clockwise180Degrees }
        270 { $tr.Rotation = [Windows.Graphics.Imaging.BitmapRotation]::Clockwise270Degrees }
    }
    $op = $dec.GetSoftwareBitmapAsync([Windows.Graphics.Imaging.BitmapPixelFormat]::Bgra8,
        [Windows.Graphics.Imaging.BitmapAlphaMode]::Premultiplied, $tr,
        [Windows.Graphics.Imaging.ExifOrientationMode]::RespectExifOrientation,
        [Windows.Graphics.Imaging.ColorManagementMode]::DoNotColorManage)
    return Await $op ([Windows.Graphics.Imaging.SoftwareBitmap])
}

function Do-OCR([string]$path, [int]$rot, [int]$page, [bool]$isPdf) {
    $dec = Get-Decoder $path $page $isPdf
    $bmp = Get-Bitmap $dec $rot $maxDim
    $res = Await ($engine.RecognizeAsync($bmp)) ([Windows.Media.Ocr.OcrResult])
    $H = [double]$bmp.PixelHeight
    $lines = New-Object System.Collections.ArrayList
    foreach ($l in $res.Lines) {
        $mh = 0.0
        foreach ($w in $l.Words) { if ($w.BoundingRect.Height -gt $mh) { $mh = $w.BoundingRect.Height } }
        $null = $lines.Add(@{ t = $l.Text; h = [int][Math]::Round(1000.0 * $mh / [Math]::Max($H, 1)) })
    }
    return @{ ok = $true; pages = $script:pages; lines = @($lines) }
}

function Do-Render([string]$path, [string]$out, [bool]$isPdf) {
    $dec = Get-Decoder $path 0 $isPdf
    $bmp = Get-Bitmap $dec 0 1800
    $fs = [System.IO.File]::Create($out)
    try {
        $ras = [System.IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream($fs)
        $enc = Await ([Windows.Graphics.Imaging.BitmapEncoder]::CreateAsync([Windows.Graphics.Imaging.BitmapEncoder]::PngEncoderId, $ras)) ([Windows.Graphics.Imaging.BitmapEncoder])
        $enc.SetSoftwareBitmap($bmp)
        AwaitAction ($enc.FlushAsync())
    } finally { $fs.Dispose() }
    return @{ ok = $true }
}

Write-Output (ConvertTo-Json -Compress -InputObject @{ ok = $true; ready = $true; lang = $engine.RecognizerLanguage.LanguageTag })
while ($true) {
    $line = [Console]::In.ReadLine()
    if ($null -eq $line -or $line -eq 'QUIT') { break }
    $a = $line.Split("`t")
    try {
        switch ($a[0]) {
            'OCR'    { $r = Do-OCR $a[1] ([int]$a[2]) ([int]$a[3]) ($a[4] -eq '1') }
            'RENDER' { $r = Do-Render $a[1] $a[2] ($a[3] -eq '1') }
            default  { $r = @{ ok = $false; err = 'comando sconosciuto' } }
        }
    } catch {
        $r = @{ ok = $false; err = $_.Exception.Message }
    }
    Write-Output (ConvertTo-Json -Compress -Depth 5 -InputObject $r)
}
