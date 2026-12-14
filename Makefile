HOST ?= $(shell hostname)
FLAKE := $(CURDIR)

.PHONY: mac-switch switch bootstrap home update clean

# Rebuild this NixOS machine.
switch:
	sudo nixos-rebuild switch --flake $(FLAKE)#$(HOST)

# Rebuild macos machine
mac-switch:
	sudo darwin-rebuild switch --flake ~/.dotfiles#work-mac

# First run after a fresh NixOS install: make bootstrap HOST=home-laptop
bootstrap:
	cp /etc/nixos/hardware-configuration.nix machines/$(HOST)-hardware.nix
	git add machines/$(HOST)-hardware.nix
	# extra-experimental-features: fresh installs have nix-command/flakes off until shared.nix lands
	sudo nixos-rebuild switch --flake $(FLAKE)#$(HOST) --extra-experimental-features 'nix-command flakes'

# Non-NixOS Linux (home-manager only).
home:
	home-manager switch -b backup --flake $(FLAKE)#$(USER)

update:
	nix flake update --flake $(FLAKE)

clean:
	sudo nix-collect-garbage -d
	nix-collect-garbage -d
	mise prune
