param([string]$Name='app',[string]$Color='#135eec')
Add-Type -AssemblyName System.Drawing
$stream = [IO.File]::Create((Join-Path (Split-Path $PSScriptRoot -Parent) "native/$Name.ico"))
$writer = [IO.BinaryWriter]::new($stream)
$sizes = @(16,24,32,48,64,128,256)
$writer.Write([uint16]0); $writer.Write([uint16]1); $writer.Write([uint16]$sizes.Count)
$offset = 6+16*$sizes.Count
$blobs = [Collections.Generic.List[byte[]]]::new()
foreach ($n in $sizes) {
    $bmp = [Drawing.Bitmap]::new($n,$n)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.ScaleTransform(($n/64.0),($n/64.0))
    $path = [Drawing.Drawing2D.GraphicsPath]::new()
    $path.AddArc(2,2,28,28,180,90); $path.AddArc(34,2,28,28,270,90)
    $path.AddArc(34,34,28,28,0,90); $path.AddArc(2,34,28,28,90,90); $path.CloseFigure()
    $brush = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml($Color))
    $g.FillPath($brush,$path)
    # K with a contrasting lower link. Wider strokes keep the tray sizes legible.
    $pen=[Drawing.Pen]::new([Drawing.Color]::White,7)
    $pen.StartCap='Round'; $pen.EndCap='Round'
    $g.DrawLine($pen,19,16,19,48)
    $g.DrawLine($pen,20,36,44,16)
    $pen.Color=[Drawing.ColorTranslator]::FromHtml('#82f6df')
    $g.DrawLine($pen,32,32,46,48)
    $mem=[IO.MemoryStream]::new();$bmp.Save($mem,[Drawing.Imaging.ImageFormat]::Png)
    $blobs.Add($mem.ToArray())
    $writer.Write([byte]($n%256));$writer.Write([byte]($n%256));$writer.Write([uint16]0)
    $writer.Write([uint16]1);$writer.Write([uint16]32);$writer.Write([int]$mem.Length);$writer.Write([int]$offset)
    $offset+=$mem.Length
    $mem.Dispose();$g.Dispose();$bmp.Dispose();$pen.Dispose();$brush.Dispose();$path.Dispose()
}
foreach ($blob in $blobs){$writer.Write($blob)}
$writer.Dispose()
