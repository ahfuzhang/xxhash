package xxhash

import (
	"math/rand"
	"strings"
	"testing"
	"unsafe"
)

var benchmarks = []struct {
	name string
	n    int64
}{
	{"4B", 4},
	{"16B", 16},
	{"100B", 100},
	{"4KB", 4e3},
	{"10MB", 10e6},
}

func BenchmarkSum64(b *testing.B) {
	for _, bb := range benchmarks {
		in := make([]byte, bb.n)
		for i := range in {
			in[i] = byte(i)
		}
		b.Run(bb.name, func(b *testing.B) {
			b.SetBytes(bb.n)
			for i := 0; i < b.N; i++ {
				_ = Sum64(in)
			}
		})
	}
}

func BenchmarkSum64String(b *testing.B) {
	for _, bb := range benchmarks {
		s := strings.Repeat("a", int(bb.n))
		b.Run(bb.name, func(b *testing.B) {
			b.SetBytes(bb.n)
			for i := 0; i < b.N; i++ {
				_ = Sum64String(s)
			}
		})
	}
}

func BenchmarkDigestBytes(b *testing.B) {
	for _, bb := range benchmarks {
		in := make([]byte, bb.n)
		for i := range in {
			in[i] = byte(i)
		}
		b.Run(bb.name, func(b *testing.B) {
			b.SetBytes(bb.n)
			for i := 0; i < b.N; i++ {
				h := New()
				h.Write(in)
				_ = h.Sum64()
			}
		})
	}
}

func BenchmarkDigestString(b *testing.B) {
	for _, bb := range benchmarks {
		s := strings.Repeat("a", int(bb.n))
		b.Run(bb.name, func(b *testing.B) {
			b.SetBytes(bb.n)
			for i := 0; i < b.N; i++ {
				h := New()
				_, _ = h.WriteString(s)
				_ = h.Sum64()
			}
		})
	}
}

func genString(l int) string {
	s := make([]byte, l)
	for i := 0; i < l; i++ {
		s[i] = (byte)(rand.Intn(127-32) + 32)
	}
	sh := *(*sliceHeader)(unsafe.Pointer(&s))
	return sh.s
	//return unsafe.String(unsafe.SliceData(s), l)
}

func shuffleStrings(a []string) {
	rand.Shuffle(len(a), func(i, j int) {
		a[i], a[j] = a[j], a[i]
	})
}

const cnt = 30000

/*
GOMAXPROCS=1 go test -test.fullpath=true -benchmem -run=^$ -bench ^BenchmarkMultiString$ github.com/cespare/xxhash/v2

goos: linux
goarch: amd64
pkg: github.com/cespare/xxhash/v2
cpu: Intel(R) Core(TM) Ultra 7 265KF
BenchmarkMultiString       45038             25347 ns/op        19706.83 MB/s          0 B/op          0 allocs/op
PASS
ok      github.com/cespare/xxhash/v2    1.432s

goos: linux
goarch: amd64
pkg: github.com/cespare/xxhash/v2
cpu: Intel(R) Core(TM) Ultra 7 265KF
BenchmarkMultiString         300           3988989 ns/op        12533.25 MB/s          0 B/op          0 allocs/op
PASS
ok      github.com/cespare/xxhash/v2    2.404s

认为慢的版本:  12636.00 MB/s, 12755.32 MB/s
*/
func BenchmarkMultiString(b *testing.B) {
	arr := make([]string, cnt)
	var bytes int64
	for i := 0; i < cnt; i++ {
		arr[i] = genString(i)
		bytes += int64(i)
	}
	shuffleStrings(arr)
	out := make([]uint64, len(arr))
	b.SetBytes(bytes)
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		b.StopTimer()
		shuffleStrings(arr)
		b.StartTimer()
		for j := 0; j < cnt; j++ {
			out[j] = Sum64String(arr[j])
		}
	}
}

/*
GOMAXPROCS=1 go test -cpu=1 -benchtime=20s -test.fullpath=true -benchmem -run=^$ -bench ^BenchmarkMultiStringV1$ github.com/cespare/xxhash/v2
go test -test.fullpath=true -benchmem -run=^$ -bench ^BenchmarkMultiStringV1$ github.com/cespare/xxhash/v2

	go test \
			  -c \
			  -gcflags="all=-N -l" \
			  -o xxhash.test \
			  github.com/cespare/xxhash/v2

			gdb --args ./xxhash.test \
			  -test.fullpath=true \
			  -test.benchmem \
			  -test.run=^$ \
			  -test.bench=^BenchmarkMultiStringV1$

(gdb) break github.com/cespare/xxhash/v2.TestBatch
(gdb) break github.com/cespare/xxhash/v2.BatchSum64String

v0  12563.48 MB/s
v1  12434.53 MB/s
prefetchA 版本 12609.89 MB/s
0  12569.05 MB/s
1  12460.84 MB/s
2  12433.96 MB/s
A  12607.64 MB/s

优化后 v1:
* 12627.78 MB/s  PREFETCHNTA  12790.43 MB/s
* 12609.18 MB/s  PREFETCHT0
* 12293.43 MB/s  PREFETCHT1
* 12577.26 MB/s  PREFETCHT2
*/
func BenchmarkMultiStringV1(b *testing.B) {
	arr := make([]string, cnt)
	var bytes int64
	for i := 0; i < cnt; i++ {
		arr[i] = genString(i)
		bytes += int64(i)
	}
	shuffleStrings(arr)
	out := make([]uint64, len(arr))
	b.SetBytes(bytes)
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		b.StopTimer()
		shuffleStrings(arr)
		b.StartTimer()
		_ = BatchSum64String(arr, out)
	}
}

/*
	gdb --args ./xxhash.test \
			  -test.fullpath=true \
			  -test.run=^TestBatch2$

break github.com/cespare/xxhash/v2.BatchSum64String
*/
func TestBatch2(t *testing.T) {
	arr := make([]string, cnt)
	var bytes int64
	for i := 0; i < len(arr); i++ {
		arr[i] = genString(i)
		bytes += int64(i)
	}
	shuffleStrings(arr)
	out := make([]uint64, len(arr))
	//
	ret := BatchSum64String(arr, out)
	if ret != int64(len(arr)) {
		t.Error("BatchSum64String fail")
		return
	}
	//
	for j := 0; j < len(arr); j++ {
		hash := Sum64String(arr[j])
		if hash != out[j] {
			t.Error("not equal:", j)
			return
		}
	}
}
