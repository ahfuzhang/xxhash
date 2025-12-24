//go:build !appengine && gc && !purego
// +build !appengine
// +build gc
// +build !purego

#include "textflag.h"

// Registers:
#define h      AX
#define d      AX
#define p      SI // pointer to advance through b
#define n      DX
#define end    BX // loop end
#define v1     R8
#define v2     R9
#define v3     R10
#define v4     R11
#define x      R12
#define prime1 R13
#define prime2 R14
#define prime4 DI

#define round(acc, x) \
	IMULQ prime2, x   \
	ADDQ  x, acc      \
	ROLQ  $31, acc    \
	IMULQ prime1, acc

// round0 performs the operation x = round(0, x).
#define round0(x) \
	IMULQ prime2, x \
	ROLQ  $31, x    \
	IMULQ prime1, x

// mergeRound applies a merge round on the two registers acc and x.
// It assumes that prime1, prime2, and prime4 have been loaded.
#define mergeRound(acc, x) \
	round0(x)         \
	XORQ  x, acc      \
	IMULQ prime1, acc \
	ADDQ  prime4, acc

// blockLoop processes as many 32-byte blocks as possible,
// updating v1, v2, v3, and v4. It assumes that there is at least one block
// to process.
#define blockLoop() \
loop:  \
	MOVQ +0(p), x  \
	round(v1, x)   \
	MOVQ +8(p), x  \
	round(v2, x)   \
	MOVQ +16(p), x \
	round(v3, x)   \
	MOVQ +24(p), x \
	round(v4, x)   \
	ADDQ $32, p    \
	CMPQ p, end    \
	JLE  loop

// func Sum64(b []byte) uint64
TEXT ·Sum64(SB), NOSPLIT|NOFRAME, $0-32
	// Load fixed primes.
	MOVQ ·primes+0(SB), prime1
	MOVQ ·primes+8(SB), prime2
	MOVQ ·primes+24(SB), prime4

	// Load slice.
	MOVQ b_base+0(FP), p
	MOVQ b_len+8(FP), n
	LEAQ (p)(n*1), end

	// The first loop limit will be len(b)-32.
	SUBQ $32, end

	// Check whether we have at least one block.
	CMPQ n, $32
	JLT  noBlocks

	// Set up initial state (v1, v2, v3, v4).
	MOVQ prime1, v1
	ADDQ prime2, v1
	MOVQ prime2, v2
	XORQ v3, v3
	XORQ v4, v4
	SUBQ prime1, v4

	blockLoop()

	MOVQ v1, h
	ROLQ $1, h
	MOVQ v2, x
	ROLQ $7, x
	ADDQ x, h
	MOVQ v3, x
	ROLQ $12, x
	ADDQ x, h
	MOVQ v4, x
	ROLQ $18, x
	ADDQ x, h

	mergeRound(h, v1)
	mergeRound(h, v2)
	mergeRound(h, v3)
	mergeRound(h, v4)

	JMP afterBlocks

noBlocks:
	MOVQ ·primes+32(SB), h

afterBlocks:
	ADDQ n, h

	ADDQ $24, end
	CMPQ p, end
	JG   try4

loop8:
	MOVQ  (p), x
	ADDQ  $8, p
	round0(x)
	XORQ  x, h
	ROLQ  $27, h
	IMULQ prime1, h
	ADDQ  prime4, h

	CMPQ p, end
	JLE  loop8

try4:
	ADDQ $4, end
	CMPQ p, end
	JG   try1

	MOVL  (p), x
	ADDQ  $4, p
	IMULQ prime1, x
	XORQ  x, h

	ROLQ  $23, h
	IMULQ prime2, h
	ADDQ  ·primes+16(SB), h

try1:
	ADDQ $4, end
	CMPQ p, end
	JGE  finalize

loop1:
	MOVBQZX (p), x
	ADDQ    $1, p
	IMULQ   ·primes+32(SB), x
	XORQ    x, h
	ROLQ    $11, h
	IMULQ   prime1, h

	CMPQ p, end
	JL   loop1

finalize:
	MOVQ  h, x
	SHRQ  $33, x
	XORQ  x, h
	IMULQ prime2, h
	MOVQ  h, x
	SHRQ  $29, x
	XORQ  x, h
	IMULQ ·primes+16(SB), h
	MOVQ  h, x
	SHRQ  $32, x
	XORQ  x, h

	MOVQ h, ret+24(FP)
	RET

// func writeBlocks(d *Digest, b []byte) int
TEXT ·writeBlocks(SB), NOSPLIT|NOFRAME, $0-40
	// Load fixed primes needed for round.
	MOVQ ·primes+0(SB), prime1
	MOVQ ·primes+8(SB), prime2

	// Load slice.
	MOVQ b_base+8(FP), p
	MOVQ b_len+16(FP), n
	LEAQ (p)(n*1), end
	SUBQ $32, end

	// Load vN from d.
	MOVQ s+0(FP), d
	MOVQ 0(d), v1
	MOVQ 8(d), v2
	MOVQ 16(d), v3
	MOVQ 24(d), v4

	// We don't need to check the loop condition here; this function is
	// always called with at least one block of data to process.
	blockLoop()

	// Copy vN back to d.
	MOVQ v1, 0(d)
	MOVQ v2, 8(d)
	MOVQ v3, 16(d)
	MOVQ v4, 24(d)

	// The number of bytes written is p minus the old base pointer.
	SUBQ b_base+8(FP), p
	MOVQ p, ret+32(FP)

	RET

// func BatchSum64String(src []string, dst []uint64) int64
// 栈空间 32 字节
// 参数， 56 字节
TEXT ·BatchSum64StringV1(SB), NOSPLIT, $32-56
	MOVQ src_ptr+0(FP), R8
	MOVQ src_cnt+8(FP), R9
	MOVQ dst_ptr+24(FP), R10
	MOVQ dst_cnt+32(FP), R11

	CMPQ R9, R11
	JNE err_cnt
	CMPQ R9, $0
	JE err_cnt

	XORQ R15, R15  // current_index = 0  // 这个寄存器没有被下层函数使用过
loop_each_string:

	// 这里进行 pre fetch
	CMPQ R9, $2
	JLT after_prefetch  // if length < 2 then goto `after_prefetch`
	MOVQ R9, AX
	SUBQ $2, AX
	CMPQ R15, AX
	JGT after_prefetch  // if current_index>=(length-2) then goto `after_prefetch`
	MOVQ R15, R14
	ADDQ $1, R14
	SHLQ $4, R14  // 下一个元素的指针
	LEAQ +0(R8)(R14*1), BX
	PREFETCHNTA (BX)
	// PREFETCHT2 (BX)
after_prefetch:	
	// 计算偏移量
	MOVQ R15, R14
	SHLQ $4, R14  // offset = R14 = index * 16
	// 1. 压栈
    // 把 Data 写到 Sum64 的参数区
	LEAQ +0(R8)(R14*1), R12
	MOVQ (R12), R13
    MOVQ R13, 0(SP)
    // Len
	LEAQ +8(R8)(R14*1), R12
	MOVQ (R12), R13
    MOVQ R13, 8(SP)
	MOVQ R13, 16(SP)  // cap
	// current_index
	MOVQ R15, ret+48(FP)
    // =========================
    // 2. 调用函数
    // =========================
    CALL ·Sum64(SB)

    // =========================
    // 3. 取返回值
    // =========================
    MOVQ 24(SP), R12
	// reload register
	MOVQ src_ptr+0(FP), R8
	MOVQ src_cnt+8(FP), R9
	MOVQ dst_ptr+24(FP), R10
	MOVQ ret+48(FP), R15
    //
	MOVQ R12, (R10)(R15*8)
	// 修改计数器
	ADDQ $1, R15
	//
	CMPQ R15, R9
	JLT loop_each_string

success:
	MOVQ R9, ret+48(FP)
	RET
err_cnt:
	MOVQ $0, ret+48(FP)
	RET

#define StringCount R8
#define DstCount R9
#define Src R10
#define PreFetchIndex R11
#define Current R12
#define CurrentData R13
#define Dst R14
#define CurrentIndex R15
// func BatchSum64String(src []string, dst []uint64) int64
// 栈空间 32 字节
// 参数， 56 字节
TEXT ·BatchSum64StringV2(SB), NOSPLIT, $32-56
	//
	MOVQ src_cnt+8(FP), StringCount
	MOVQ dst_cnt+32(FP), DstCount
	// 判断
	CMPQ StringCount, DstCount
	JNE err_cnt
	CMPQ StringCount, $0
	JE err_cnt
	CMPQ StringCount, $1
	JE only_one

	XORQ CurrentIndex, CurrentIndex  // current_index = 0  // 这个寄存器没有被下层函数使用过
	MOVQ src_ptr+0(FP), Src
loop_each_string:
	LEAQ -2(StringCount), PreFetchIndex
	CMPQ CurrentIndex, PreFetchIndex  // if CurrentIndex>(StringCount-1) then goto `after_prefetch`
	JGT after_prefetch
	// do prefetch
	LEAQ 1(CurrentIndex), PreFetchIndex
	SHLQ $4, PreFetchIndex
	LEAQ +0(Src)(PreFetchIndex*1), PreFetchIndex
	PREFETCHNTA (PreFetchIndex)
	//PREFETCHT2 (PreFetchIndex)
after_prefetch:
	// 获取字符串指针
	MOVQ CurrentIndex, Current
	SHLQ $4, Current
	LEAQ +0(Src)(Current*1), Current
	MOVQ (Current), CurrentData
	MOVQ CurrentData, 0(SP)  // ptr
	MOVQ +8(Current), CurrentData
	MOVQ CurrentData, 8(SP)  // len
	// 调用函数
    CALL ·Sum64(SB)
    // 取返回值
    MOVQ 24(SP), CurrentData
	// reload register
	MOVQ src_ptr+0(FP), Src
	MOVQ src_cnt+8(FP), StringCount
	MOVQ dst_ptr+24(FP), Dst
    // write result
	MOVQ CurrentData, (Dst)(CurrentIndex*8)
	// 修改计数器
	ADDQ $1, CurrentIndex
	//
	CMPQ CurrentIndex, StringCount
	JLT loop_each_string

success:
	MOVQ R9, ret+48(FP)
	RET
err_cnt:
	MOVQ $0, ret+48(FP)
	RET
only_one:
	MOVQ src_ptr+0(FP), R8
	MOVQ (R8), R13
    MOVQ R13, 0(SP)  // ptr
	MOVQ +8(R8), R13
	MOVQ R13, 8(SP)  // length
	//MOVQ R13, 16(SP)  // cap  // no need to set cap
	CALL ·Sum64(SB)
	MOVQ 24(SP), R13
	MOVQ dst_ptr+24(FP), R10
	MOVQ R13, (R10)
	MOVQ $1, ret+48(FP)
	RET

// func BatchSum64String(src []string, dst []uint64) int64
// 栈空间 32 字节
// 参数， 56 字节
TEXT ·BatchSum64String(SB), NOSPLIT, $32-56
	//
	MOVQ src_cnt+8(FP), StringCount
	MOVQ dst_cnt+32(FP), DstCount
	// 判断
	CMPQ StringCount, DstCount
	JNE err_cnt
	CMPQ StringCount, $0
	JE err_cnt
	CMPQ StringCount, $1
	JE only_one

	XORQ CurrentIndex, CurrentIndex  // current_index = 0  // 这个寄存器没有被下层函数使用过
	MOVQ src_ptr+0(FP), Src
loop_each_string:
	LEAQ -2(StringCount), PreFetchIndex
	CMPQ CurrentIndex, PreFetchIndex  // if CurrentIndex>(StringCount-1) then goto `after_prefetch`
	JGT after_prefetch
	// do prefetch
	LEAQ 1(CurrentIndex), PreFetchIndex
	SHLQ $4, PreFetchIndex
	LEAQ +0(Src)(PreFetchIndex*1), PreFetchIndex
	PREFETCHNTA (PreFetchIndex)
	//PREFETCHT2 (PreFetchIndex)
after_prefetch:
	// 获取字符串指针
	MOVQ CurrentIndex, Current
	SHLQ $4, Current
	LEAQ +0(Src)(Current*1), Current
	// SSE
	// 使用 avx2 指令集导致劣化
	//VMOVDQU (Current), X0
	//VMOVDQU X0, (SP)
	// 使用 sse  // 不支持 sse3 指令
	//MOVDDUP (Current), X0
	//MOVDDUP X0, (SP)
	//
	MOVQ (Current), CurrentData
	MOVQ CurrentData, 0(SP)  // ptr
	MOVQ +8(Current), CurrentData
	MOVQ CurrentData, 8(SP)  // len
	// 调用函数
    CALL ·Sum64(SB)
    // 取返回值
    MOVQ 24(SP), CurrentData
	// reload register
	MOVQ src_ptr+0(FP), Src
	MOVQ src_cnt+8(FP), StringCount
	MOVQ dst_ptr+24(FP), Dst
    // write result
	MOVQ CurrentData, (Dst)(CurrentIndex*8)
	// 修改计数器
	ADDQ $1, CurrentIndex
	//
	CMPQ CurrentIndex, StringCount
	JLT loop_each_string

success:
	//MOVQ src_cnt+8(FP), StringCount
	MOVQ StringCount, ret+48(FP)
	RET
err_cnt:
	MOVQ $0, ret+48(FP)
	RET
only_one:
	MOVQ src_ptr+0(FP), R8
	MOVQ (R8), R13
    MOVQ R13, 0(SP)  // ptr
	MOVQ +8(R8), R13
	MOVQ R13, 8(SP)  // length
	//MOVQ R13, 16(SP)  // cap  // no need to set cap
	CALL ·Sum64(SB)
	MOVQ 24(SP), R13
	MOVQ dst_ptr+24(FP), R10
	MOVQ R13, (R10)
	MOVQ $1, ret+48(FP)
	RET

