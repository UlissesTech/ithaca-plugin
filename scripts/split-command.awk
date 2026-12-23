# Splits a shell command into simple commands. Prints one word per line, a line
# holding \036 after each command, and \035 for a newline inside a word. The
# inside of each $( ) follows at the end, one per line, after a leading \034.
# It reads enough shell to tell a command from quoted text and heredoc bodies;
# it is not a full parser.

{ src = src $0 "\n" }

END {
  n = length(src); i = 1; word = ""; open = 0; pending = 0
  while (i <= n) {
    c = substr(src, i, 1)
    if (c == "\\") {
      d = substr(src, i + 1, 1)
      if (d != "\n") { word = word d; open = 1 }
      i += 2
    } else if (c == "'") {
      open = 1; i++
      while (i <= n && (c = substr(src, i, 1)) != "'") { word = word c; i++ }
      i++
    } else if (c == "\"") {
      open = 1; i = quoted(i + 1)
    } else if (c == "$" && substr(src, i + 1, 1) == "(") {
      open = 1; i = substitution(i)
    } else if (c == "<" && substr(src, i, 3) == "<<<") {
      flush(); i += 3
    } else if (c == "<" && substr(src, i + 1, 1) == "<") {
      flush(); i = heredoc_word(i + 2)
    } else if (c == "\n") {
      endcmd(); i++
      while (pending > 0) i = skip_body(i)
    } else if (c == " " || c == "\t") {
      flush(); i++
    } else if (c == "&" && (substr(src, i - 1, 1) == ">" || substr(src, i + 1, 1) == ">")) {
      word = word c; open = 1; i++
    } else if (index(";&|()`", c)) {
      endcmd(); i++
    } else if (c == "#" && !open) {
      while (i <= n && substr(src, i, 1) != "\n") i++
    } else {
      word = word c; open = 1; i++
    }
  }
  endcmd()
  for (i = 1; i <= subs; i++) { gsub(/\n/, "\035", inside[i]); print "\034" inside[i] }
}

function flush() {
  if (open) { gsub(/\n/, "\035", word); print word; words++ }
  word = ""; open = 0
}

function endcmd() {
  flush()
  if (words) print "\036"
  words = 0
}

# Reads a double-quoted string from p; returns the position after its quote.
function quoted(p,   ch, nx) {
  while (p <= n) {
    ch = substr(src, p, 1)
    if (ch == "\"") return p + 1
    if (ch == "\\") {
      nx = substr(src, p + 1, 1)
      if (nx == "\n") { p += 2; continue }
      if (index("\"\\$`", nx)) { word = word nx; p += 2; continue }
    }
    if (ch == "$" && substr(src, p + 1, 1) == "(") { p = substitution(p); continue }
    word = word ch; p++
  }
  return p
}

# Copies $( ... ) into the word as text, heredoc bodies included.
function substitution(p,   depth, ch, start, q, save) {
  start = p; depth = 0
  while (p <= n) {
    ch = substr(src, p, 1)
    if (ch == "\\") { p += 2; continue }
    if (ch == "'") {
      p++
      while (p <= n && substr(src, p, 1) != "'") p++
    } else if (ch == "\"") {
      save = word; q = quoted(p + 1); word = save; p = q; continue
    } else if (ch == "<" && substr(src, p, 2) == "<<" && substr(src, p, 3) != "<<<") {
      p = heredoc_word(p + 2)
      while (p <= n && substr(src, p, 1) != "\n") p++
      p++
      while (pending > 0) p = skip_body(p)
      continue
    } else if (ch == "(") {
      depth++
    } else if (ch == ")") {
      depth--
      if (depth == 0) { p++; break }
    }
    p++
  }
  word = word substr(src, start, p - start)
  # $(( )) is arithmetic.
  if (substr(src, start + 2, 1) != "(") inside[++subs] = substr(src, start + 2, p - start - 3)
  return p
}

function heredoc_word(p,   ch, w) {
  dash = 0
  if (substr(src, p, 1) == "-") { dash = 1; p++ }
  while (substr(src, p, 1) == " " || substr(src, p, 1) == "\t") p++
  w = ""
  while (p <= n && !index(" \t\n;&|()<>", ch = substr(src, p, 1))) {
    if (!index("'\"\\", ch)) w = w ch
    p++
  }
  pending++; delim[pending] = w; strip[pending] = dash
  return p
}

# Skips the body of the oldest pending heredoc; returns the position after it.
function skip_body(p,   e, line, k, d, s) {
  d = delim[1]; s = strip[1]
  while (p <= n) {
    e = index(substr(src, p), "\n")
    line = e ? substr(src, p, e - 1) : substr(src, p)
    p = e ? p + e : n + 1
    if (s) sub(/^\t+/, "", line)
    if (line == d) break
  }
  for (k = 1; k < pending; k++) { delim[k] = delim[k + 1]; strip[k] = strip[k + 1] }
  pending--
  return p
}
