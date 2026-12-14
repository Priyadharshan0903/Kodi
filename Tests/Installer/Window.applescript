-- Identify the reopened volume's own window without changing its view settings.
on run argv
    set rootFolder to (POSIX file (item 1 of argv)) as alias
    set rootPath to POSIX path of rootFolder
    tell application "Finder"
        activate
        open rootFolder
        repeat 20 times
            repeat with w in Finder windows
                if (POSIX path of (target of w as alias)) = rootPath then
                    set index of w to 1
                    log ("Finder window: " & (name of w) & ", icon size: " & (icon size of icon view options of w))
                    return id of w
                end if
            end repeat
            delay 1
        end repeat
    end tell
    error "Finder did not open the mounted installer at " & rootPath
end run
