@echo off
rem Runs the Verilator sim in WSL, then prints the FST path to open in Surfer
cd /d %~dp0
wsl -d Ubuntu-24.04 -e bash -lc "./sim/run.sh"
