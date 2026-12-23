function Get-DsDisplay([datetime]$now, $rules) {
    $current = $null
    $today = $now.Date
    for ($offset = 0; $offset -le 15; $offset++) {
        $day = $today.AddDays($offset)
        $dates = $rules.years.PSObject.Properties[[string]$day.Year]
        if (!$dates) { break }
        $offDay = ($rules.weekendOffPeak -and [int]$day.DayOfWeek -in 0,6) -or $day.ToString('yyyy-MM-dd') -in $dates.Value
        $bounds = @(0,1440)
        $ranges = @()
        if (!$offDay) {
            foreach ($window in $rules.windows) {
                $start,$end = $window.Split('-')
                $a,$b = $start.Split(':'); $from = 60*[int]$a+[int]$b
                $a,$b = $end.Split(':'); $to = 60*[int]$a+[int]$b
                $bounds += $from,$to
                $ranges += @{from=$from;to=$to}
            }
        }
        $bounds = @($bounds | Sort-Object -Unique)
        for ($i=0; $i -lt $bounds.Count-1; $i++) {
            $minute = $bounds[$i]
            if ($day.AddMinutes($bounds[$i+1]) -le $now) { continue }
            $peak = $false
            foreach ($r in $ranges) {
                if ($r.from -lt $r.to) { $inside = $minute -ge $r.from -and $minute -lt $r.to }
                else { $inside = $r.from -ne $r.to -and ($minute -ge $r.from -or $minute -lt $r.to) }
                if ($inside) { $peak = $true; break }
            }
            if ($null -eq $current) { $current = $peak; $name = if ($peak) {'Deepseek峰段'} else {'Deepseek谷段'} }
            if ($current -ne $peak) {
                $left = [int][Math]::Ceiling(($day.AddMinutes($minute)-$now).TotalMinutes)
                $days = [int][Math]::Floor($left/1440)
                $hours = [int][Math]::Floor(($left%1440)/60)
                $minutes = $left%60
                return ("{0}`n剩余：{1}天`n{2}小时{3}分" -f $name,$days,$hours,$minutes)
            }
        }
    }
    if ($null -ne $current) { return "$name`n剩余：—" }
    return "Deepseek —`n剩余：—"
}
