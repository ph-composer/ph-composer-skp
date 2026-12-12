#!/bin/zsh
# Development only. Native SketchUp menu reads and presses for the building-versions spikes, through System
# Events. Each call records the frontmost process, fronts SketchUp, raises its document window, acts, and hands
# focus back on every path. Never guesses a name: `read` lists a menu with enabled states first. Host spikes
# SP-1 to SP-4 for planning/features/unscheduled/building-versions/SPIKES.md.
#
#   native.sh read Edit                      every item of Edit (and its submenus) with enabled state
#   native.sh press Edit "Delete"            presses one item, only if enabled; prints its state
#   native.sh press Edit "Group" "Explode"   presses an item of a submenu
#   native.sh undo | redo                    presses the item whose name starts with "Undo"/"Redo"; prints it
#   native.sh windows                        windows, sheets and their buttons
#   native.sh button "Create"                clicks a button in the front window's sheet, or the front window
set -u
mode="$1"; shift
osascript - "$mode" "$@" <<'APPLESCRIPT'
on itemsOf(theMenu, indent)
	set out to ""
	tell application "System Events"
		repeat with mi in menu items of theMenu
			set n to name of mi
			if n is missing value then set n to "-"
			set out to out & indent & n & " | " & (enabled of mi as text) & linefeed
			try
				set subMenu to menu 1 of mi
				set out to out & my itemsOf(subMenu, indent & "    ")
			end try
		end repeat
	end tell
	return out
end itemsOf

on run argv
	set mode to item 1 of argv
	tell application "System Events" to set prev to name of first process whose frontmost is true
	set result_text to ""
	try
		tell application "System Events"
			set frontmost of process "SketchUp" to true
			delay 0.8
			tell process "SketchUp"
				try
					perform action "AXRaise" of (first window whose name contains ".skp")
				end try
				delay 0.4
				if mode is "read" then
					set result_text to my itemsOf(menu 1 of menu bar item (item 2 of argv) of menu bar 1, "")
				else if mode is "press" then
					if (count of argv) is 3 then
						set target to menu item (item 3 of argv) of menu 1 of menu bar item (item 2 of argv) of menu bar 1
					else
						set target to menu item (item 4 of argv) of menu 1 of menu item (item 3 of argv) of menu 1 of menu bar item (item 2 of argv) of menu bar 1
					end if
					set isOn to enabled of target
					if isOn then
						click target
						set result_text to "pressed " & (name of target) & " (enabled true)"
					else
						set result_text to "NOT pressed " & (name of target) & " (enabled false)"
					end if
				else if mode is "undo" or mode is "redo" then
					if mode is "undo" then
						set prefix to "Undo"
					else
						set prefix to "Redo"
					end if
					set target to first menu item of menu 1 of menu bar item "Edit" of menu bar 1 whose name starts with prefix
					set label to name of target
					if enabled of target then
						click target
						set result_text to "pressed " & label
					else
						set result_text to "NOT pressed " & label & " (disabled)"
					end if
				else if mode is "windows" then
					repeat with w in windows
						set result_text to result_text & "window: " & (name of w as text) & linefeed
						try
							repeat with b in buttons of w
								set result_text to result_text & "  button: " & (name of b as text) & linefeed
							end repeat
						end try
						try
							repeat with s in sheets of w
								set result_text to result_text & "  sheet" & linefeed
								repeat with b in buttons of s
									set result_text to result_text & "    button: " & (name of b as text) & linefeed
								end repeat
							end repeat
						end try
					end repeat
				else if mode is "button" then
					set bname to item 2 of argv
					try
						set docw to first window whose name contains ".skp"
						click button bname of sheet 1 of docw
						set result_text to "clicked sheet button " & bname & " on " & (name of docw)
					on error
						click button bname of window 1
						set result_text to "clicked window button " & bname & " on " & (name of window 1)
					end try
				end if
			end tell
		end tell
	on error errMsg
		set result_text to "ERROR: " & errMsg
	end try
	delay 0.3
	tell application "System Events" to set frontmost of process prev to true
	return result_text & linefeed & "(focus returned to " & prev & ")"
end run
APPLESCRIPT
