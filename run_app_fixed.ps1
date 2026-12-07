$ErrorActionPreference = "Stop"

$flutterBin = "C:\Users\batuyerelhesap\tools\flutter\bin"
$gitBin = "C:\Program Files\Git\cmd"
$system32 = "C:\Windows\System32"
$powershellBin = "C:\Windows\System32\WindowsPowerShell\v1.0"
$javaHome = "C:\Users\batuyerelhesap\AppData\Local\Programs\Eclipse Adoptium\jdk-17.0.20.8-hotspot"

$env:JAVA_HOME = $javaHome
$env:PATH = "$system32;$powershellBin;$gitBin;$flutterBin;$javaHome\bin"

Set-Location "C:\Users\batuyerelhesap\Desktop\android_tracker_app\tracker_app"

Write-Host "Flutter environment ready."
Write-Host "Java home: $env:JAVA_HOME"
Write-Host "Project folder: C:\Users\batuyerelhesap\Desktop\android_tracker_app\tracker_app"

flutter doctor
flutter pub get
flutter run -d emulator-5554
