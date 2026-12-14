-- Read the reopened Finder window. Never set its view or background during verification.
on run argv
    set rootFolder to (POSIX file (item 1 of argv)) as alias
    set expectedPicture to (POSIX file ((item 1 of argv) & "/.background/Welcome.tiff")) as alias
    tell application "Finder"
        activate
        open rootFolder
        repeat 30 times
            try
                set installerWindow to front Finder window
                if (target of installerWindow as alias) = rootFolder then
                    set opts to icon view options of installerWindow
                    if (background picture of opts as alias) = expectedPicture and (icon size of opts) = 80 then
                        return id of installerWindow
                    end if
                end if
            end try
            delay 1
        end repeat
    end tell
    error "Finder did not load the packaged welcome artwork at the expected icon size."
end run
