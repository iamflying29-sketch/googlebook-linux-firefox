import struct, sys, datetime

def u16(b,o): return struct.unpack('<H',b[o:o+2])[0]
def u32(b,o): return struct.unpack('<I',b[o:o+4])[0]
def u64(b,o): return struct.unpack('<Q',b[o:o+8])[0]

path = sys.argv[1]
b = open(path,'rb').read()
sig = b[:4]
print('sig', sig, 'size', len(b))
assert sig == b'MDMP'
nstreams = u32(b,8); dirrva = u32(b,12)
ts = u32(b,20)
print('streams', nstreams, 'time', datetime.datetime.utcfromtimestamp(ts))
dirs = {}
for i in range(nstreams):
    o = dirrva + i*12
    t = u32(b,o); sz = u32(b,o+4); rva = u32(b,o+8)
    dirs[t] = (rva,sz)
    print('  stream type 0x%x sz %d @ %d' % (t, sz, rva))

def rdstr(rva):
    ln = u32(b,rva)
    return b[rva+4:rva+4+ln].decode('utf-16-le','replace')

mods = []
if 4 in dirs:
    rva,sz = dirs[4]; n = u32(b,rva)
    for i in range(n):
        o = rva+4 + i*108
        base = u64(b,o); size = u32(b,o+8); name = rdstr(u32(b,o+12))
        mods.append((base,base+size,name))
    print('modules: %d' % n)

def modof(ip):
    for lo,hi,n in mods:
        if lo <= ip < hi: return '%s+0x%x' % (n.split('/')[-1], ip-lo)
    return '0x%x' % ip

# Exception stream
crash_tid = None
if 6 in dirs:
    rva,sz = dirs[6]
    tid = u32(b,rva); crash_tid = tid
    code = u32(b,rva+8); flags = u32(b,rva+12)
    rec = u64(b,rva+16); addr = u64(b,rva+24)
    npc = u32(b,rva+32)
    params = [u64(b,rva+40+i*8) for i in range(min(npc,15))]
    print('EXCEPTION tid=%d code=0x%x flags=0x%x addr=0x%x params=%s' % (tid, code, flags, addr, [hex(p) for p in params]))
    ctxsz = u32(b,rva+40+15*8); ctxrva = u32(b,rva+44+15*8)
    print('exc ctx rva %d sz %d' % (ctxrva, ctxsz))
    # AMD64 CONTEXT: rip @ +264, rsp @ +152
    if ctxsz > 300:
        rip = u64(b,ctxrva+264); rsp = u64(b,ctxrva+152); rbp = u64(b,ctxrva+160)
        print('exc RIP=%s RSP=0x%x RBP=0x%x' % (modof(rip), rsp, rbp))

# Breakpad info
if 0x47670001 in dirs:
    rva,sz = dirs[0x47670001]
    print('BREAKPAD validity=0x%x dump_tid=%d req_tid=%d' % (u32(b,rva), u32(b,rva+4), u32(b,rva+8)))

# SystemInfo
if 7 in dirs:
    rva,sz = dirs[7]
    print('SYSINFO arch=%d ncpu=%d' % (u16(b,rva), b[rva+20]))

# Thread list
if 3 in dirs:
    rva,sz = dirs[3]; n = u32(b,rva)
    print('threads: %d' % n)
    for i in range(n):
        o = rva+4 + i*48
        tid = u32(b,o)
        stack_start = u64(b,o+24); ssize = u32(b,o+32); srva = u32(b,o+36)
        csz = u32(b,o+40); crva = u32(b,o+44)
        if csz > 300:
            rip = u64(b,crva+264); rsp = u64(b,crva+152)
        else:
            rip = rsp = 0
        mark = ' <<<< CRASHED' if tid == crash_tid else ''
        print('  tid %5d rip=%s stack=[0x%x..0x%x] memsz=%d%s' % (tid, modof(rip), stack_start-ssize, stack_start, ssize, mark))
        if tid == crash_tid:
            stack = b[srva:srva+ssize]
            base = stack_start-ssize
            print('  --- candidate return addresses on crashed stack ---')
            seen = 0
            for j in range(0, len(stack)-8, 8):
                v = u64(stack,j)
                for lo,hi,nm in mods:
                    if lo <= v < hi:
                        print('    [rsp+0x%x] %s+0x%x' % (j, nm.split('/')[-1], v-lo)); seen += 1; break
                if seen > 60: break
