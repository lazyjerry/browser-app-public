// makeicon 畫出 APP 圖示並輸出各尺寸 PNG，由 scripts/make-icons.sh 呼叫。
// 用法：go run ./scripts/makeicon <master PNG> <輸出目錄> <尺寸>...，輸出 <輸出目錄>/icon_<尺寸>.png。
//
// 來源圖是 imagegen 產生的 1254×1254 RGBA master。程式裁掉外圍離群像素，
// 將主圖縮進平台安全邊界，再直接為每個尺寸取樣；透明度全程保留。
package main

import (
	"fmt"
	"image"
	"image/color"
	"image/png"
	"math"
	"os"
	"path/filepath"
	"strconv"
)

type rgba struct{ r, g, b, a float64 }

// masterCrop 排除 imagegen 在主圖上方留下的離群像素；safeMin/safeMax
// 將圖形放進 macOS app icon grid 的 824×824 安全區。
const (
	masterCropX, masterCropY, masterCropSide = 107.0, 140.0, 1010.0
	safeMin, safeMax                         = 100.0, 924.0
)

type master struct {
	w, h int
	px   []rgba
}

func loadMaster(path string) (*master, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	src, _, err := image.Decode(f)
	if err != nil {
		return nil, err
	}
	bnd := src.Bounds()
	if bnd.Dx() < int(masterCropX+masterCropSide) || bnd.Dy() < int(masterCropY+masterCropSide) {
		return nil, fmt.Errorf("master PNG 太小：需要至少 %.0f×%.0f，實際是 %d×%d", masterCropX+masterCropSide, masterCropY+masterCropSide, bnd.Dx(), bnd.Dy())
	}
	p := &master{w: bnd.Dx(), h: bnd.Dy(), px: make([]rgba, bnd.Dx()*bnd.Dy())}
	for y := 0; y < p.h; y++ {
		for x := 0; x < p.w; x++ {
			r, g, b, a := src.At(bnd.Min.X+x, bnd.Min.Y+y).RGBA()
			p.px[y*p.w+x] = rgba{
				float64(r) / 0xffff,
				float64(g) / 0xffff,
				float64(b) / 0xffff,
				float64(a) / 0xffff,
			}
		}
	}
	return p, nil
}

func (p *master) at(x, y int) rgba {
	x = max(0, min(p.w-1, x))
	y = max(0, min(p.h-1, y))
	return p.px[y*p.w+x]
}

// sample 取來源座標 [x0,x1)×[y0,y1) 的預乘 RGBA 平均值。
// 範圍不到一個像素時改用雙線性內插。
func (p *master) sample(x0, y0, x1, y1 float64) rgba {
	if x1-x0 <= 1 {
		cx, cy := (x0+x1)/2-0.5, (y0+y1)/2-0.5
		ix, iy := int(math.Floor(cx)), int(math.Floor(cy))
		fx, fy := cx-float64(ix), cy-float64(iy)
		top := mix(p.at(ix, iy), p.at(ix+1, iy), fx)
		bottom := mix(p.at(ix, iy+1), p.at(ix+1, iy+1), fx)
		return mix(top, bottom, fy)
	}
	var sum rgba
	var n float64
	for y := int(math.Floor(y0)); y < int(math.Ceil(y1)); y++ {
		for x := int(math.Floor(x0)); x < int(math.Ceil(x1)); x++ {
			c := p.at(x, y)
			sum.r, sum.g, sum.b, sum.a = sum.r+c.r, sum.g+c.g, sum.b+c.b, sum.a+c.a
			n++
		}
	}
	return rgba{sum.r / n, sum.g / n, sum.b / n, sum.a / n}
}

func mix(c1, c2 rgba, t float64) rgba {
	return rgba{
		c1.r + (c2.r-c1.r)*t,
		c1.g + (c2.g-c1.g)*t,
		c1.b + (c2.b-c1.b)*t,
		c1.a + (c2.a-c1.a)*t,
	}
}

func render(src *master, size int) *image.NRGBA {
	img := image.NewNRGBA(image.Rect(0, 0, size, size))
	scale := float64(size) / 1024
	srcPx := masterCropSide / (safeMax - safeMin) / scale

	for py := 0; py < size; py++ {
		for px := 0; px < size; px++ {
			x, y := (float64(px)+0.5)/scale, (float64(py)+0.5)/scale
			if x >= safeMin && x < safeMax && y >= safeMin && y < safeMax {
				sx := masterCropX + (x-safeMin)/(safeMax-safeMin)*masterCropSide
				sy := masterCropY + (y-safeMin)/(safeMax-safeMin)*masterCropSide
				c := src.sample(sx, sy, sx+srcPx, sy+srcPx)
				if c.a == 0 {
					continue
				}
				img.SetNRGBA(px, py, color.NRGBA{
					R: uint8(math.Round(c.r / c.a * 255)),
					G: uint8(math.Round(c.g / c.a * 255)),
					B: uint8(math.Round(c.b / c.a * 255)),
					A: uint8(math.Round(c.a * 255)),
				})
			}
		}
	}
	return img
}

func main() {
	if len(os.Args) < 4 {
		fmt.Fprintln(os.Stderr, "用法：makeicon <master PNG> <輸出目錄> <尺寸>...")
		os.Exit(2)
	}
	src, err := loadMaster(os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	dir := os.Args[2]
	if err := os.MkdirAll(dir, 0o755); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	for _, arg := range os.Args[3:] {
		size, err := strconv.Atoi(arg)
		if err != nil || size <= 0 {
			fmt.Fprintln(os.Stderr, "尺寸要是正整數：", arg)
			os.Exit(2)
		}
		if err := writePNG(filepath.Join(dir, "icon_"+arg+".png"), render(src, size)); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
	}
}

func writePNG(path string, img image.Image) error {
	f, err := os.Create(path)
	if err != nil {
		return err
	}
	if err := png.Encode(f, img); err != nil {
		f.Close()
		return err
	}
	return f.Close()
}
