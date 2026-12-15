	; 2026-09-15: RNLoader removed entirely - confirmed dead code for this
	; whole project series, see main.asm's own note at the loader-selection
	; site. Rochabian's own suggestion.
	XDEF	pgloader
	XDEF	pgloader_end
pgloader:
	;incbin	"cd32loader.bin"
	include	"cd32loader.asm"
pgloader_end
