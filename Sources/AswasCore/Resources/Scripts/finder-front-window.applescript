on run
    try
        tell application "Finder"
            if (count windows) is 0 then error "Finder has no readable front window." number -1728
            set windowReference to front window
            return my windowJSON(windowReference)
        end tell
    on error errorMessage number errorNumber
        error errorMessage number errorNumber
    end try
end run

on frontWindowIdentity()
    try
        tell application "Finder"
            if (count windows) is 0 then return "{\"found\":false}"
            set windowReference to front window
            set windowID to id of windowReference
            set windowBounds to bounds of windowReference
        end tell
        return "{" & ¬
            "\"found\":true," & ¬
            "\"id\":" & windowID & "," & ¬
            "\"bounds\":[" & my boundsJSON(windowBounds) & "]" & ¬
            "}"
    on error errorMessage number errorNumber
        return "{" & ¬
            "\"found\":false," & ¬
            "\"errorNumber\":" & errorNumber & "," & ¬
            "\"message\":\"" & my jsonEscape(errorMessage) & "\"" & ¬
            "}"
    end try
end frontWindowIdentity

on windowIDList()
    tell application "Finder"
        set idList to id of every window
    end tell
    set previousDelimiters to AppleScript's text item delimiters
    set AppleScript's text item delimiters to ","
    set joinedIDs to idList as text
    set AppleScript's text item delimiters to previousDelimiters
    return "[" & joinedIDs & "]"
end windowIDList

on windowBoundsByID(windowIDText)
    set requestedID to windowIDText as integer
    try
        tell application "Finder"
            if not (exists window id requestedID) then return "{\"found\":false}"
            set windowBounds to bounds of window id requestedID
        end tell
        return "{\"found\":true,\"bounds\":[" & my boundsJSON(windowBounds) & "]}"
    on error
        return "{\"found\":false}"
    end try
end windowBoundsByID

on bringWindowToFront(windowIDText)
    set requestedID to windowIDText as integer
    try
        tell application "Finder"
            if not (exists window id requestedID) then return "{\"success\":false}"
            -- Finder activating itself on request also works when aswas was opened
            -- from the menu bar and macOS declines a direct app activation.
            activate
            set index of window id requestedID to 1
        end tell
        return "{\"success\":true}"
    on error errorMessage number errorNumber
        return "{" & ¬
            "\"success\":false," & ¬
            "\"errorNumber\":" & errorNumber & "," & ¬
            "\"message\":\"" & my jsonEscape(errorMessage) & "\"" & ¬
            "}"
    end try
end bringWindowToFront

on setWindowTarget(windowIDText, targetPath)
    set requestedID to windowIDText as integer
    try
        tell application "Finder"
            if not (exists window id requestedID) then error "The Finder tab no longer exists." number -1728
            set target of window id requestedID to (POSIX file targetPath as alias)
        end tell
        return "{\"success\":true}"
    on error errorMessage number errorNumber
        return "{" & ¬
            "\"success\":false," & ¬
            "\"errorNumber\":" & errorNumber & "," & ¬
            "\"message\":\"" & my jsonEscape(errorMessage) & "\"" & ¬
            "}"
    end try
end setWindowTarget

on windowJSON(windowReference)
    tell application "Finder"
        set windowID to id of windowReference
        set windowIndex to index of windowReference
        set windowName to name of windowReference
        set windowBounds to bounds of windowReference
        set windowPath to POSIX path of (target of windowReference as alias)
        set windowView to my normalizedViewName((current view of windowReference) as text)
    end tell

    return "{" & ¬
        "\"id\":" & windowID & "," & ¬
        "\"index\":" & windowIndex & "," & ¬
        "\"name\":\"" & my jsonEscape(windowName) & "\"," & ¬
        "\"path\":\"" & my jsonEscape(windowPath) & "\"," & ¬
        "\"bounds\":[" & my boundsJSON(windowBounds) & "]," & ¬
        "\"viewMode\":\"" & windowView & "\"" & ¬
        "}"
end windowJSON

on normalizedViewName(viewName)
    if viewName is "icon view" then return "icon"
    if viewName is "list view" then return "list"
    if viewName is "column view" then return "column"
    if viewName is "flow view" or viewName is "group view" then return "gallery"
    return "unknown"
end normalizedViewName

on boundsJSON(windowBounds)
    return ((item 1 of windowBounds) as text) & "," & ¬
        ((item 2 of windowBounds) as text) & "," & ¬
        ((item 3 of windowBounds) as text) & "," & ¬
        ((item 4 of windowBounds) as text)
end boundsJSON

on jsonEscape(value)
    set escapedValue to value as text
    set escapedValue to my replaceText(escapedValue, "\\", "\\\\")
    set escapedValue to my replaceText(escapedValue, "\"", "\\\"")
    set escapedValue to my replaceText(escapedValue, return, "\\n")
    set escapedValue to my replaceText(escapedValue, linefeed, "\\n")
    set escapedValue to my replaceText(escapedValue, tab, "\\t")
    return escapedValue
end jsonEscape

on replaceText(value, searchText, replacementText)
    set previousDelimiters to AppleScript's text item delimiters
    set AppleScript's text item delimiters to searchText
    set valueParts to text items of value
    set AppleScript's text item delimiters to replacementText
    set replacedValue to valueParts as text
    set AppleScript's text item delimiters to previousDelimiters
    return replacedValue
end replaceText
