#!/bin/sh
# Makes every icon of the app from two pictures with a transparent background:
#   assets/icon/icon.png             the glass pig on a gold coin
#   assets/icon/icon-monochrome.png  the same pig without colour. Android reads
#                                    only its transparency and adds its own tint
# Needs ffmpeg. Run from app/:  sh tool/make_icons.sh
set -e
cd "$(dirname "$0")/.."
colour=assets/icon/icon.png mono=assets/icon/icon-monochrome.png

# make <source> <out> <size> <share of the size the picture takes> [background]
make() {
  inner=$(awk "BEGIN{print int($3*$4/2+.5)*2}")
  ffmpeg -v error -y -f lavfi -i "color=${5:-black@0}:s=$3x$3,format=rgba" -i "$1" -filter_complex \
    "[1]format=rgba,premultiply=inplace=1,scale=$inner:$inner:flags=lanczos,unpremultiply=inplace=1[p];[0][p]overlay=(W-w)/2:(H-h)/2:format=auto${5:+,format=rgb24}" \
    -frames:v 1 -update 1 "$2"
}

res=android/app/src/main/res
for d in mdpi:1 hdpi:1.5 xhdpi:2 xxhdpi:3 xxxhdpi:4; do
  dir=$res/mipmap-${d%%:*} n=${d##*:}
  make $colour $dir/ic_launcher.png "$(awk "BEGIN{print 48*$n}")" 1
  # Launchers cut a shape out of these: the picture stays inside the middle 66 of 108.
  layer=$(awk "BEGIN{print 108*$n}")
  make $colour $dir/ic_launcher_foreground.png "$layer" .62
  make $mono $dir/ic_launcher_monochrome.png "$layer" .62
done
make $mono $res/drawable/notification_icon_android2.png 128 1

# A browser tab is tiny: the picture fills it, without the margin it has elsewhere.
make $colour web/favicon.png 96 1.14
tmp=$(mktemp -d)
for n in 16 32 48; do make $colour "$tmp/$n.png" $n 1.14; done
ffmpeg -v error -y -i "$tmp/16.png" -i "$tmp/32.png" -i "$tmp/48.png" -map 0 -map 1 -map 2 web/favicon.ico
rm -r "$tmp"
make $colour web/icons/Icon.png 512 1
make $colour web/icons/apple-touch-icon.png 180 .86 white
for n in 192 512; do
  make $colour web/icons/Icon-$n.png $n 1
  make $colour web/icons/Icon-maskable-$n.png $n .76 white
  make $mono web/icons/Icon-monochrome-$n.png $n .76
done

ios=ios/Runner/Assets.xcassets
for n in 120 180 1024; do
  make $colour $ios/AppIcon.appiconset/Icon-App-${n}x$n@1x.png $n .86 white
done
for name in "icon" "icon 1" "icon 2"; do
  make $colour "$ios/LaunchImage.imageset/$name.png" 1000 1
done
