-- Open the volume in Finder exactly as a downloader would; leave its view settings alone.
on run argv
    set mountedDisk to (POSIX file (item 1 of argv)) as alias
    set diskName to name of (info for mountedDisk)
    set expandWindow to (count of argv) > 1
    tell application "Finder"
        activate
        open mountedDisk
        repeat 20 times
            if exists Finder window diskName then
                set index of Finder window diskName to 1
                if expandWindow then
                    set bounds of Finder window diskName to {20, 50, 1140, 770}
                    delay 1
                end if
                return id of Finder window diskName
            end if
            delay 1
        end repeat
        error "Finder did not open " & diskName & ". Windows: " & (name of every Finder window as string)
    end tell
end run
