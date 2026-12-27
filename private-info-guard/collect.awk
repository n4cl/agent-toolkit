# git log -p -U0 の出力から、足された行だけを「行番号: 内容」の形で取り出す。
# AI に行番号を数えさせず、消した行などの余計なものも渡さないため。

/^commit:/ && left <= 0 { print "\n==== コミット " substr($0, 8); next }
/^diff --git / && left <= 0 { print "\n-- ファイル " substr($0, 12); next }
/^@@ / && left <= 0 {
  # @@ -a,b +c,d @@ の b と d が、続く行数を表す
  split($2, old, ","); split($3, new, ",")
  line = substr(new[1], 2) + 0
  left = (old[2] == "" ? 1 : old[2]) + (new[2] == "" ? 1 : new[2])
  next
}
left > 0 {
  if (/^\+/) { print line ": " substr($0, 2); line++; left-- }
  else if (/^-/) left--
  next
}
/^Binary files / { print "（バイナリのため中身は省略）"; next }
/^(index|---|\+\+\+|new file|deleted file|old mode|new mode|similarity|dissimilarity|rename|copy|remerge) / { next }
/^\\ / { next }
{ print }
