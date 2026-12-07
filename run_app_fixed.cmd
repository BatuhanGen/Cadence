@echo off
setlocal
set "PATH=C:\Windows\System32;C:\Windows\System32\WindowsPowerShell\v1.0;C:\Program Files\Git\cmd;C:\Users\batuyerelhesap\tools\flutter\bin;%PATH%"
cd /d "C:\Users\batuyerelhesap\Desktop\android_tracker_app\tracker_app"
printf "Flutter environment ready.\n"
printf "Project folder: C:\Users\batuyerelhesap\Desktop\android_tracker_app\tracker_app\n"
flutter doctor
flutter pub get
flutter run
