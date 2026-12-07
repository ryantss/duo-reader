# Shared by the verification scripts. Selects Xcode 27.1 when it is installed.
if [ -d /Applications/Xcode_27.1.app/Contents/Developer ]; then
  export DEVELOPER_DIR=/Applications/Xcode_27.1.app/Contents/Developer
fi
