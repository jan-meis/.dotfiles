#!/bin/sh
# OSC 133 navigation, keeping the output's start as the repeat anchor.
set -eu
pane=$1
direction=$2
include=$3

format() {
    tmux display-message -p -t "$pane" "$1"
}
send() {
    tmux send-keys -t "$pane" -X "$@"
}
position() {
    send history-top
    send start-of-line
    if [ "$1" -gt 0 ]; then
        tmux send-keys -t "$pane" -N "$1" -X cursor-down
    fi
    send start-of-line
    if [ "$2" -gt 0 ]; then
        tmux send-keys -t "$pane" -N "$2" -X cursor-right
    fi
}

selected=$(format '#{selection_present}')
anchor=$(format '#{@output_selection_y}')
tmux copy-mode -t "$pane"
send clear-selection
if [ "$selected" = 1 ] && [ -n "$anchor" ]; then
    position "$anchor" 0
fi

send "${direction}-prompt" -o
# Calculate backing-grid row explicitly (copy_cursor_y is viewport-relative).
anchor=$(format '#{history_size} #{copy_cursor_y} #{scroll_position}')
set -- $anchor
anchor=$(( $1 + $2 - $3 ))
tmux set-option -p -t "$pane" @output_selection_y "$anchor"
send select-output

if [ "$(format '#{selection_present}')" != 1 ]; then
    # Older/incomplete markers: select up to the following prompt instead.
    send begin-selection
    send next-prompt
    send cursor-up
    send end-of-line
fi

if [ "$include" = prompt ]; then
    # select-output leaves the cursor at the end; extend its start to the prompt.
    send other-end
    send previous-prompt
    send start-of-line
fi
send stop-selection
