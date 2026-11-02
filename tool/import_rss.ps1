# Fetches public club RSS into UNVERIFIED DRAFTS. Never connects to Supabase.
# Windows PowerShell 5.1+ / PowerShell 7. No third-party XML dependencies.
[CmdletBinding()]
param(
  [string]$Output = 'imported/news-drafts.json',
  [string]$InputFile,
  [ValidateRange(1,30)][int]$TimeoutSeconds = 15
)

$ErrorActionPreference = 'Stop'
$projectRoot = [System.IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
$maxBytes = 5 * 1024 * 1024
$feedUrl = 'https://alwashmclub.sa/home/feed/'

function Resolve-ProjectPath([string]$Value) {
  if ([System.IO.Path]::IsPathRooted($Value)) {
    $target = [System.IO.Path]::GetFullPath($Value)
  } else {
    $target = [System.IO.Path]::GetFullPath((Join-Path $projectRoot $Value))
  }
  $prefix = $projectRoot.TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
  if (-not $target.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw 'The file path must remain inside the project.'
  }
  $relative = $target.Substring($prefix.Length)
  if ($relative -match '^(\.git|\.backups|config)([\\/]|$)' -or $relative -match '(^|[\\/])\.env') {
    throw 'Configuration, backup, and Git paths are protected.'
  }
  return $target
}

function Get-HttpsUri([string]$Value) {
  $parsed = $null
  if ([System.Uri]::TryCreate($Value, [System.UriKind]::Absolute, [ref]$parsed) -and
      $parsed.Scheme -eq 'https' -and -not $parsed.UserInfo -and $parsed.Host) {
    return $parsed
  }
  return $null
}

$httpClient = $null
$response = $null
$networkStream = $null
$memory = $null
$cancellation = $null
$xmlStream = $null
$reader = $null
$sha = $null
try {
  $outputPath = Resolve-ProjectPath $Output
  if (-not $outputPath.EndsWith('.json', [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Output must be a JSON file.'
  }
  if ($InputFile) {
    $inputPath = Resolve-ProjectPath $InputFile
    if ((Get-Item -LiteralPath $inputPath).Length -gt $maxBytes) { throw 'RSS exceeds 5 MiB.' }
    $bytes = [System.IO.File]::ReadAllBytes($inputPath)
  } else {
    Add-Type -AssemblyName System.Net.Http
    $httpClient = [System.Net.Http.HttpClient]::new()
    $httpClient.Timeout = [TimeSpan]::FromSeconds($TimeoutSeconds)
    $httpClient.DefaultRequestHeaders.UserAgent.ParseAdd('AlwashmContentImporter/1.0')
    $cancellation = [System.Threading.CancellationTokenSource]::new()
    $cancellation.CancelAfter($TimeoutSeconds * 1000)
    $response = $httpClient.GetAsync($feedUrl,
      [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead,
      $cancellation.Token).GetAwaiter().GetResult()
    [void]$response.EnsureSuccessStatusCode()
    if ($response.Content.Headers.ContentLength -gt $maxBytes) { throw 'RSS exceeds 5 MiB.' }
    $networkStream = $response.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
    $memory = [System.IO.MemoryStream]::new()
    $buffer = [byte[]]::new(8192)
    do {
      $count = $networkStream.ReadAsync($buffer, 0, $buffer.Length, $cancellation.Token).GetAwaiter().GetResult()
      if ($count -gt 0) {
        if ($memory.Length + $count -gt $maxBytes) { throw 'RSS exceeds 5 MiB.' }
        $memory.Write($buffer, 0, $count)
      }
    } while ($count -gt 0)
    $bytes = $memory.ToArray()
  }

  # Reject DTD and external entities. Never use XML regex or evaluate feed text.
  $settings = [System.Xml.XmlReaderSettings]::new()
  $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
  $settings.XmlResolver = $null
  $settings.MaxCharactersInDocument = $maxBytes
  $settings.IgnoreComments = $true
  $xmlStream = [System.IO.MemoryStream]::new([byte[]]$bytes)
  $reader = [System.Xml.XmlReader]::Create($xmlStream, $settings)
  $document = [System.Xml.XmlDocument]::new()
  $document.XmlResolver = $null
  $document.Load($reader)
  if (-not $document.SelectSingleNode('/rss/channel')) { throw 'Expected an RSS 2.0 channel.' }

  $records = [System.Collections.Generic.List[object]]::new()
  $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
  $sha = [System.Security.Cryptography.SHA256]::Create()
  $fetchedAt = [DateTimeOffset]::UtcNow.ToString('o')
  $skipped = 0
  $items = @($document.SelectNodes('/rss/channel/item'))
  if ($items.Count -gt 200) { throw 'Feed exceeds 200 items; review a smaller snapshot.' }
  foreach ($item in $items) {
    $titleNode = $item.SelectSingleNode('title')
    $linkNode = $item.SelectSingleNode('link')
    if (-not $titleNode -or -not $linkNode) { $skipped++; continue }
    $title = [System.Net.WebUtility]::HtmlDecode($titleNode.InnerText).Trim() -replace '[\r\n]+', ' '
    $source = Get-HttpsUri $linkNode.InnerText.Trim()
    if (-not $title -or $title.Length -gt 500 -or -not $source -or
        $source.Host -notin @('alwashmclub.sa', 'www.alwashmclub.sa') -or
        $title -match '[<>]' -or
        ([System.Net.WebUtility]::UrlDecode($title + ' ' + $source.AbsoluteUri) -match '\b(casino|jackpot|slots?|betting|gambl(e|ing))\b')) {
      $skipped++; continue
    }
    $builder = [System.UriBuilder]::new($source)
    $builder.Fragment = ''
    $source = $builder.Uri
    if (-not $seen.Add($source.AbsoluteUri)) { $skipped++; continue }
    $digest = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($source.AbsoluteUri))).Replace('-', '').ToLowerInvariant()
    $sourceDate = $null
    $dateNode = $item.SelectSingleNode('pubDate')
    $parsedDate = [DateTimeOffset]::MinValue
    if ($dateNode -and [DateTimeOffset]::TryParse($dateNode.InnerText,
        [Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::AllowWhiteSpaces, [ref]$parsedDate)) {
      $sourceDate = $parsedDate.ToUniversalTime().ToString('o')
    }
    $image = $null
    foreach ($media in @($item.SelectNodes("*[local-name()='enclosure' or local-name()='content' or local-name()='thumbnail']"))) {
      $candidate = Get-HttpsUri $media.GetAttribute('url')
      if ($candidate -and $candidate.AbsolutePath -match '\.(jpe?g|png|webp)$') {
        $image = $candidate.AbsoluteUri
        break
      }
    }
    $records.Add([ordered]@{
      id = 'rss-' + $digest.Substring(0, 32)
      kind = 'news'
      title = $title
      body = ''
      image_url = $image
      source_url = $source.AbsoluteUri
      source_date = $sourceDate
      verified_at = $null
      published = $false
      details = [ordered]@{
        import_source = 'rss'
        feed_url = $feedUrl
        fetched_at = $fetchedAt
        requires_review = $true
      }
    })
  }
  [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($outputPath)) | Out-Null
  $json = ConvertTo-Json -InputObject $records.ToArray() -Depth 8
  [System.IO.File]::WriteAllText($outputPath, $json, [System.Text.UTF8Encoding]::new($false))
  Write-Output ('Imported {0} unverified news drafts; skipped {1}. No database write.' -f $records.Count, $skipped)
} catch {
  Write-Error ('RSS import failed: ' + $_.Exception.Message)
  exit 1
} finally {
  foreach ($resource in @($reader, $xmlStream, $sha, $networkStream, $memory, $response, $httpClient, $cancellation)) {
    if ($null -ne $resource) { $resource.Dispose() }
  }
}
