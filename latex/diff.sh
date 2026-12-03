#!/bin/sh
# LaTeX 版を前の版と比べ, 追加を青, 削除を赤の取り消し線で組み込んだ差分 PDF を作る (latexdiff). どこから呼んでもよい.
#
#   ./diff.sh <前の版>      前の版は git のコミット (タグ, ブランチでもよい), 前の版の latex/ の写し, または .tex 1 本
#
# 出力は latex/main_diff-<前の版>.pdf. 新しい版は作業ツリーの main.tex (\input したファイルも比べる).
# 前の版が別の場所にあった (フォルダを動かした) ときも, 同じ名前の main.tex を探して比べる.
# 削除した文が紙面に入るので, 行やページの割り付けは実物とずれる.
# 文献リスト (.bbl) の中身は比べない. 本文の \cite が変われば, その場所に印が付く.
# latexdiff と ulem が要る: tlmgr install latexdiff ulem
set -eu
cd "$(dirname "$0")"
[ -d "$HOME/Library/TinyTeX/bin/universal-darwin" ] && PATH="$HOME/Library/TinyTeX/bin/universal-darwin:$PATH"

MAIN=main.tex
[ $# -eq 1 ] || { echo "使い方: $0 <前の版 (コミット, ディレクトリ, .tex)>" >&2; exit 2; }
command -v latexdiff >/dev/null 2>&1 || { echo "latexdiff が無い. tlmgr install latexdiff ulem で入れること." >&2; exit 1; }
old=$1
tmp=$(mktemp -d "${TMPDIR:-/tmp}/latexdiff.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

if [ -d "$old" ]; then
  old_main=$old/$MAIN
  name=$(basename "$old")
elif [ -f "$old" ]; then
  old_main=$old
  name=$(basename "$old" .tex)
elif git rev-parse --verify --quiet "$old^{commit}" >/dev/null 2>&1; then
  # 前の版で場所が違うときは, パスの後ろ側が同じ場所を探す (papers/icaiic/latex → icaiic/latex → latex).
  p=$(git rev-parse --show-prefix)
  p=${p%/}
  until git cat-file -e "$old:$p/$MAIN" 2>/dev/null; do
    case $p in
      */*) p=${p#*/} ;;
      *) echo "$old に $MAIN が見つからない. 前の版をディレクトリで渡すこと." >&2; exit 1 ;;
    esac
  done
  git -C "$(git rev-parse --show-toplevel)" archive "$old" "$p" | tar -x -C "$tmp"
  old_main=$tmp/$p/$MAIN
  name=$(git rev-parse --short "$old")
else
  echo "$old はコミットでもディレクトリでも .tex でもない." >&2
  exit 1
fi

# 新しい版は .tex だけを写して比べる (--flatten は .bbl があると文献リストを展開し, 前の版に .bbl が無いと全体が追加に見える).
mkdir "$tmp/new"
find . -name '*.tex' ! -name 'main_diff-*' | tar -cf - -T - | tar -xf - -C "$tmp/new"

out=main_diff-$name
# 追加は latexdiff の既定 (青の波線) から波線を外し, 色を少し暗くする.
mark() {
  latexdiff --flatten -t UNDERLINE "$@" "$old_main" "$tmp/new/$MAIN" 2>"$tmp/latexdiff.log" \
    | sed -e 's|\\providecommand{\\DIFadd}\[1\]{.*} %DIF PREAMBLE|\\providecommand{\\DIFadd}[1]{{\\protect\\color[rgb]{0,0.27,0.8}#1}} %DIF PREAMBLE|' \
          -e 's|\\providecommand{\\DIFdel}\[1\]{.*} %DIF PREAMBLE|\\providecommand{\\DIFdel}[1]{{\\protect\\color[rgb]{0.8,0,0}\\sout{#1}}} %DIF PREAMBLE|' \
    > "$out.tex"
  [ -s "$out.tex" ] || { cat "$tmp/latexdiff.log" >&2; exit 1; }
  latexmk -pdf -interaction=nonstopmode -halt-on-error "$out.tex" >"$tmp/latexmk.log" 2>&1
}

if ! mark; then
  # latexdiff は表の行の増減に印を付けると組めない TeX を出すことがある. 表の中には印を付けずに組み直す.
  echo "表の中に印を付けると組めなかったので, 表 (tabular) は新しい版をそのまま出す."
  latexmk -C "$out.tex" >/dev/null 2>&1 || true
  if ! mark --config 'PICTUREENV=(?:picture|DIFnomarkup|tabular)[\w\d*@]*'; then
    tail -30 "$tmp/latexmk.log" >&2
    echo "組めなかった. 印を付けたソースは $(pwd)/$out.tex にある." >&2
    exit 1
  fi
fi
latexmk -c "$out.tex" >/dev/null 2>&1
n_add=$(grep -v 'DIF PREAMBLE' "$out.tex" | grep -c '\\DIFaddbegin' || true)
n_del=$(grep -v 'DIF PREAMBLE' "$out.tex" | grep -c '\\DIFdelbegin' || true)
rm -f "$out.tex" "$out.bbl"
echo "$(pwd)/$out.pdf: 追加のある行 $n_add, 削除のある行 $n_del"
