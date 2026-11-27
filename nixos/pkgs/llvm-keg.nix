{
	lib,
	libgcc,
	llvmPackages,
	wrapBintoolsWith,
	runCommandMinimal,
	rustc,
	tree-sitter,
	lndir,
}: runCommandMinimal "llvm-keg" {

	nativeBuildInputs = [
		lndir
	];

	clang = llvmPackages.stdenv.cc;
	lld = wrapBintoolsWith {
		bintools = llvmPackages.bintools;
	};

	libgcc = libgcc.out;

	llvm = llvmPackages.llvm.out;
	llvmDev = llvmPackages.llvm.dev;
	libclang = llvmPackages.libclang;

	rustc = rustc.out;
	rustcMan = rustc.man;

	treesitter = tree-sitter;

	meta.description = "llvm tools not in /bin";
} <| lib.dedent ''
	mkdir -p "$out/opt/llvm"
	lndir -silent "$clang" "$out/opt/llvm"
	lndir -silent "$lld" "$out/opt/llvm"
	lndir -silent "$llvm" "$out/opt/llvm"
	lndir -silent "$libclang" "$out/opt/llvm"
	ln -s "$llvmDev/bin/llvm-config" "$out/opt/llvm/bin/llvm-config"
	mkdir -p "$out/opt/llvm/include"

	# Bleh. libstdc++ includes.
	lndir -silent "$libgcc/include" "$out/opt/llvm/include"

	lndir -silent "$rustc" "$out/opt/llvm"
	lndir -silent "$rustcMan" "$out/opt/llvm"

	lndir -silent "$treesitter" "$out/opt/llvm"
''
