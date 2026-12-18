// devnames_probe.vsh asks Windows for its own list of device names (QueryDosDeviceW) and prints
// what os.mkdir returns for `\\?\<name>`, to find names that behave like `\\?\UNC`.
// Run: <compiler> run devnames_probe.vsh, with a V that has vlang/v#34774. The names are tried on
// a GitHub runner only (GITHUB_ACTIONS=true); elsewhere it runs the controls and counts the names.
// Nothing is removed except the control's own folder.
// trace: name `UNC` -> p = `\\?\UNC`; before = os.exists(p) = false; m = os.mkdir(p) = `OK` on a
// runner; after = os.exists(p) = false. The row is `\\?\UNC before=false mkdir=OK after=false`,
// and after a row with `OK` comes a line `target of UNC: [...]` with QueryDosDeviceW's answer.
// controls: must pass (made): `\\?\<tmp>\devnames_ok_<pid>` -> before=false mkdir=OK after=true.
// must fail: `\\?\<tmp>\devnames_missing_<pid>\a` -> mkdir=err 3. Known row, runner only: `UNC`,
// tried first -> mkdir=OK after=false.
import os

fn C.QueryDosDeviceW(name &u16, target &u16, max u32) u32

// query returns the strings QueryDosDeviceW gives for `name`, or every device name for ''.
fn query(name string) []string {
	mut size := 65536
	for size <= 8 * 1024 * 1024 {
		mut buf := []u16{len: size}
		wname := name.to_wide()
		n := if name == '' {
			C.QueryDosDeviceW(unsafe { nil }, &u16(buf.data), u32(size))
		} else {
			C.QueryDosDeviceW(wname, &u16(buf.data), u32(size))
		}
		if n == 0 {
			// 122: the buffer is too small.
			if C.GetLastError() != 122 {
				return []
			}
			size *= 4
			continue
		}
		mut found := []string{}
		mut start := 0
		for i in 0 .. int(n) {
			if buf[i] != 0 {
				continue
			}
			if i > start {
				// The buffer holds UTF-16 text that ends at index i.
				found << unsafe { string_from_wide2(&u16(buf.data) + start, i - start) }
			}
			start = i + 1
		}
		return found
	}
	return []
}

fn try_mkdir(p string) string {
	os.mkdir(p) or { return 'err ${err.code()}' }
	return 'OK'
}

fn row(p string) string {
	before := os.exists(p)
	m := try_mkdir(p)
	after := os.exists(p)
	println('${p:-44} before=${before:-5} mkdir=${m:-9} after=${after}')
	return m
}

tmp := os.vtmp_dir()
ok := '\\\\?\\' + os.join_path(tmp, 'devnames_ok_${os.getpid()}')
missing := '\\\\?\\' + os.join_path(tmp, 'devnames_missing_${os.getpid()}', 'a')
println('--- controls')
print('control pass: ')
row(ok)
os.rmdir(ok) or {}
println('control fail: mkdir=${try_mkdir(missing)}')
names := query('')
println('--- ${names.len} device names, UNC among them: ${'UNC' in names}')
if os.getenv('GITHUB_ACTIONS') != 'true' {
	println('not on a GitHub runner: no name is tried')
	exit(0)
}
print('known row:    ')
row('\\\\?\\UNC')
println('--- rows')
mut by_result := map[string]int{}
for name in names {
	p := '\\\\?\\' + name
	m := row(p)
	by_result[m]++
	if m == 'OK' {
		println('    target of ${name}: ${query(name)}')
	}
}
println('--- counts by mkdir result: ${by_result}')
