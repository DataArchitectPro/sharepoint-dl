PREFIX   ?= $(HOME)/.local
DESTDIR  ?=
BINDIR    = $(DESTDIR)$(PREFIX)/bin
DATADIR   = $(DESTDIR)$(PREFIX)/share/sharepoint-dl
MANDIR    = $(DESTDIR)$(PREFIX)/share/man/man1

.PHONY: install uninstall check

install: check
	install -d '$(BINDIR)' '$(DATADIR)'
	install -m644 share/sharepoint-dl/cookies-export.py '$(DATADIR)/'
	install -m755 share/sharepoint-dl/sharepoint-dl.bash '$(DATADIR)/sharepoint-dl.bash'
	cd '$(BINDIR)' && ln -sfn ../share/sharepoint-dl/sharepoint-dl.bash sharepoint-dl
	$(MAKE) install-man

install-man:
	install -d '$(MANDIR)'
	install -m644 man/sharepoint-dl.1 '$(MANDIR)/'

uninstall:
	rm -f '$(BINDIR)/sharepoint-dl'
	rm -f '$(DATADIR)/sharepoint-dl.bash' '$(DATADIR)/cookies-export.py'
	rmdir -p --ignore-fail-on-non-empty '$(DATADIR)' 2>/dev/null || true
	rm -f '$(MANDIR)/sharepoint-dl.1'

check:
	@bash -n share/sharepoint-dl/sharepoint-dl.bash
	@test -r share/sharepoint-dl/cookies-export.py
