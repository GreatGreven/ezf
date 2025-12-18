#!/usr/bin/env bash
#########################################################################
# Script     : ezf
# Source     :
# Author     : Eric Grevillius 2023
# Description: A general purpose interactive bash filter
# Parametrar :
#        --no-savescreen :   makes all the printed text scrollable,
#                            used for debug purposes.
# STDIN      : [anything|none]
# STDOUT     : A selected line form the input
#
#
# Date   Id  Description
# ====== === =============================================================
# 221230 EGR Created script
#########################################################################

# Preparing name
name="${0##*/}"

if [ -n "$DEBUG" ]; then
    echo "Running $name $$"
    set -x  # Similar to verbose mode (-v), but expands commands
    set -o pipefail  # Causes a pipeline to return the exit status of the last command in the pipe that returned a non-zero return value.
fi

end () {
    # Catch exitcode parameter
    exitcode="$1"

    ########## Remove workfiles here ##########
    rm -f "$UNFILTERED_FILE" >/dev/null
    rm -f "$FILTERED_FILE" >/dev/null

    # Reset trap
    trap INT

    if $SCREEN_IS_SET; then
        # reset screen
        if $SAVESCREEN && [ -n "$TTY" ]; then
            tput rmcup >&3
        fi
    fi

    # Always close the channel tied to file descriptor 3
    exec 3>&-
    if [ -n "$RETURN_LINE" ]; then
        echo "$RETURN_LINE"
    fi
    if [ -n "$DEBUG" ]; then
        #set +e
        #set +u
        set +x
        set +o pipefail
    fi

    exit "$exitcode"
}

usage () {
    echo "usage: $name "
}

# Catch any interupt signals
trap "end 1" INT

SEARCH_TERM=""
HIGHLIGHT_COLOR="[34m"
RESET_COLOR="[00m"
SCREEN_IS_SET=false
ESCAPED=false
DISPLAY_END=
DISPLAY_START=
DISPLAY_RANGE=$(( $(tput lines) - 2 ))
DISPLAY_SELECT=
DISPLAY_FILE="$TTY"
SELECT_INDEX_OFFSET=0
DISPLAY_NUMBER_OF_BLANKS=0
SAVESCREEN=true
RETURN_LINE=

# Parse all arguments
while [[ $# -gt 0 ]]; do
    key="$1"
    case $key in
    --no-savescreen)
        SAVESCREEN=false
        ;;
    --search-term)
        SEARCH_TERM="$2"
        shift
        ;;
    --lines)
        LINES="$2"
        DISPLAY_RANGE=$(( LINES - 2 ))
        shift
        ;;
    --columns)
        COLUMNS="$2"
        shift
        ;;
    --display-file)
        DISPLAY_FILE=$2
        shift
        ;;
    -h|-u|--help|--usage)
        usage
        end 0
        ;;
    *)
        echo "$key"
        ;;
    esac
    shift
done

########## Workfiles ##########
UNFILTERED_FILE="/tmp/${name}_$$.input"
FILTERED_FILE="/tmp/${name}_$$.filtered"
# This opens a new channel on file descriptor 3
exec 3<> "$DISPLAY_FILE"

########## Write your program here ##########
display_output () {
    {
        OUTPUT_FILE=$(determine_outputfile \
            "$SEARCH_TERM" \
            "$UNFILTERED_FILE" \
            "$FILTERED_FILE"); \
        calculate_display \
            "$OUTPUT_FILE"; \
        print_lines \
            "$SEARCH_TERM" \
            "$HIGHLIGHT_COLOR" \
            "$RESET_COLOR" \
            "$OUTPUT_FILE" \
            >&3; \
    }
}
filter () {
    local pattern="$1"
    local input_file="$2"
    local output_file="$3"
    local grep_pattern
    grep_pattern=$(grepify_pattern "$pattern")
    grep -iE "$grep_pattern" "$input_file" > "$output_file"
    true
}

reverse_lines () {
    cat - | sed '1!G;h;$!d'
}

escape_slashes() {
    echo "$1" | \
        sed 's/\\\+$/\\\\/g' | \
        sed 's/\//\//g'
}

grepify_pattern () {
    local pattern=$1
    escape_slashes "$pattern"
}

case_insensivate () {
    local in_word="$1"
    local out_word=""
    local i=1
    local char
    while [ "$i" -le "${#in_word}" ]; do
        char=$(echo "$in_word" | cut -c "$i")
        case "$char" in
            [a-zA-Z])
                typeset -u upper_char="$char"
                lower_char=$(echo "$upper_char" | tr '[:upper:]' '[:lower:]')
                out_word="${out_word[$lower_char$upper_char]}"
                ;;
            \[|\{)
                j=$i
                while [ "$j" -lt "${#in_word}" ] && \
                      [ "${in_word:$j:1}" != "]" ] && \
                      [ "${in_word:$j:1}" != "}" ]
                do
                    out_word="$out_word${in_word:$j:1}"
                    (( j+=1 ))
                done
                (( i+=j-i-1 ))
                ;;
            *)
                out_word="$out_word$char"
        esac
        (( i+=1 ))
    done
    echo "$out_word"
}

print_lines () {
    local pattern="$1"
    local highlight_color="$2"
    local reset_color="$3"
    local output_file="$4"
    pattern=$(case_insensivate "$pattern")
    local trunkate_length=$(( COLUMNS - 5 ))
    (
    #move cursor to top-line
    if $SAVESCREEN; then
        tput rc >&3
    fi
    print_blanks
    sed -n "${DISPLAY_START},${DISPLAY_END}p" "$output_file" | \
        reverse_lines | \
        sed "s/^\(.\{$trunkate_length\}\).*/\1.../" | \
        awk '{printf "%-*s\n", '$(( COLUMNS - 2 ))', $0}' | \
        highlight \
            "$pattern" \
            "$highlight_color" \
            "$reset_color" | \
        print_selection \
        && \
        print_prompt ) >&3
}

print_blanks () {
    yes "$(tput el)" | head -n "$DISPLAY_NUMBER_OF_BLANKS"
}

highlight () {
    local pattern="$1"
    local highlight_color="$2"
    local reset_color="$3"
    local sed_pattern
    sed_pattern=$(sedify_pattern "$pattern" "$highlight_color" "$reset_color")
    cat - | sed "$sed_pattern"
}

sedify_pattern () {
    # TODO : split pattern and expand into sed-search-pattern
    local pattern="$1"
    pattern=$(escape_slashes "$1")
    local highlight_color="$2"
    local reset_color="$3"
    if [ "$pattern" != '' ]; then
        printf "%s" "s:\($pattern\):$highlight_color\1$reset_color:g"
    else
        printf "%s" "s/\(.*\)/\1/"
    fi
}

print_selection () {
    cat - | \
        sed 's/^\(.*\)$/  \1/g' | \
        sed "${DISPLAY_SELECT}s/^ />/"
}

print_prompt () {
    if $SAVESCREEN; then
        #move cursor to input-line
        tput cup "$DISPLAY_RANGE" 0
    fi
    eval printf %.0s- \{1.."${COLUMNS:-$(tput cols)}"\}; echo
    if $SAVESCREEN; then
        tput el
    fi
    printf "%s" " > $SEARCH_TERM"
}

determine_outputfile () {
    local pattern="$1"
    local unfiltered_file="$2"
    local filtered_file="$3"
    local output_file
    output_file="$unfiltered_file" && [ -n "$pattern" ] && output_file="$filtered_file"
    echo "$output_file"
}

calculate_display () {
    local output_file="$1"
    if [ "$DISPLAY_RANGE" -ge "$DISPLAY_END" ]; then
        DISPLAY_START=1
        DISPLAY_NUMBER_OF_BLANKS=$(( "$DISPLAY_RANGE" - "$DISPLAY_END" ))
    else
        DISPLAY_START=$(( "$DISPLAY_END" - "$DISPLAY_RANGE" + 1 ))
        DISPLAY_NUMBER_OF_BLANKS=0
    fi
    if [ "$SELECT_INDEX_OFFSET" -lt 0 ]; then # Scroll down
        if [ "$DISPLAY_END" -lt "$(wc -l < "$output_file" | xargs)" ]; then # Allow to scroll down
            (( DISPLAY_START+=1 ))
            (( DISPLAY_END+=1 ))
        fi
        (( SELECT_INDEX_OFFSET+=1 ))
    elif [ "$SELECT_INDEX_OFFSET" -gt "$(( "$DISPLAY_END" - "$DISPLAY_START" ))" ]; then # Scroll up
        if [ "$DISPLAY_START" -gt 1 ]; then # Allow to scroll up
            (( DISPLAY_START-=1 ))
            (( DISPLAY_END-=1 ))
        fi
        (( SELECT_INDEX_OFFSET-=1 ))
    fi
    DISPLAY_SELECT=$(( ( DISPLAY_END - DISPLAY_START ) - SELECT_INDEX_OFFSET + 1 ))
}

find_return_line () {
    local output_file="$1"
    local desired_line=$(( "$DISPLAY_END" - "$SELECT_INDEX_OFFSET" ))
    reverse_lines < "$output_file" | \
        sed -n "${desired_line}p"
}

if [ -z "$TTY" ]; then
    echo 'The terminal-device is not set'
    echo 'Add the following to your .profile'
    echo '    '"'export TTY=\$\(tty\)'"
    end 2
fi

if [ -z "$COLUMNS" ]; then
    COLUMNS=$(tput cols)
fi

# Test stdin
if tty -s; then #Input is the terminal
    # TODO : Add integration with .gitignore
    find .  -type f -print 2>/dev/null \
        | sed '1d; s/\.\///' > "$UNFILTERED_FILE"
else # Something is piped into this script
    cat - > "$UNFILTERED_FILE"
fi

# save and clear screen
if $SAVESCREEN; then
    tput smcup >&3
    tput clear >&3
    tput sc >&3
fi
SCREEN_IS_SET=true

DISPLAY_END=$(wc -l < "$UNFILTERED_FILE" | xargs)
calculate_display \
    "$UNFILTERED_FILE"
print_lines \
    "$SEARCH_TERM" \
    "$HIGHLIGHT_COLOR" \
    "$RESET_COLOR" \
    "$UNFILTERED_FILE" \

while true; do
    read -rsN1 INPUT_CHAR < "$TTY"
    ps -p "$display_pid" >/dev/null 2>&1 && kill -9 "$display_pid" >/dev/null 2>&1

# TODO : Clear screen if print-command is interrupted
# TODO : improve search_term to extend continuously over the line and not in one
#        sequence
# TODO : implement multiple search_terms when divided by space


    case $INPUT_CHAR in
        [a-zA-Z0-9./\*!_-]|$'\177'|$'\b'|\\|\ )
            if $ESCAPED; then # time to move the cursor
                if [ "$INPUT_CHAR" == O ]; then # skip this but stay escaped
                    continue
                fi
                if [ "$INPUT_CHAR" == A ]; then # move up
                    if [ "$SELECT_INDEX_OFFSET" -le "$(( "$DISPLAY_END" - "$DISPLAY_START" ))" ]; then
                        (( SELECT_INDEX_OFFSET+=1 ))
                    fi
                elif [ "$INPUT_CHAR" == B ]; then # move down
                    if [ "$SELECT_INDEX_OFFSET" -ge 0 ]; then
                        (( SELECT_INDEX_OFFSET-=1 ))
                    fi
                fi
                ESCAPED=false
            else
                SELECT_INDEX_OFFSET=0
                if [ "$INPUT_CHAR" == $'\177' ] || [ "$INPUT_CHAR" == $'\b' ]; then # backspace
                    SEARCH_TERM=${SEARCH_TERM%?}
                else
                    SEARCH_TERM+=$INPUT_CHAR
                fi
                filter \
                    "$SEARCH_TERM" \
                    "$UNFILTERED_FILE" \
                    "$FILTERED_FILE"
                DISPLAY_END=$(wc -l < "$FILTERED_FILE" | xargs)
            fi
            display_output &
            display_pid=$!
            disown
            ;;
        $'\n')      # carriage return
            OUTPUT_FILE=$(determine_outputfile \
                "$SEARCH_TERM" \
                "$UNFILTERED_FILE" \
                "$FILTERED_FILE")
            RETURN_LINE=$(find_return_line "$OUTPUT_FILE")
            break
            ;;
        $'\E')      # escape
            ESCAPED=true
            ;;
        *)
            if [ -n "$VERBOSE" ]; then
                printf ' ~ invalid input:\"%q\"' "$INPUT_CHAR" >&2
            fi
            ;;
    esac
done

# Default ending
end 0
