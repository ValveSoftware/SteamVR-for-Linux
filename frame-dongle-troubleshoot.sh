#!/bin/bash

# This is a very quickly-written script to try to track down and spot the most-commonly-seen
# problems with using the Steam Frame wireless dongle on Linux. As new things turn up, the
# script will be revised.
#
# It's written to have the first part of the line easily parsed automatically, for later use;
# the first word will be PROBLEM:<class>: to denote actual problems (and easily surface what 
# type they are, INFO:<class>: for something intended for the user to read, 
# and either FAILURE or SUCCESS on the final line.

echo -- Steam Frame Wireless Dongle Troubleshooting script v0.5
echo --
echo -- Lines beginning with PROBLEM are issues which will prevent the dongle from working.
echo -- Lines beginning with INFO may not prevent the dongle from working, but are worth looking into.
echo ""


# KERNEL/DRIVER CHECKS -------------------------------------------------------

KERNEL_CURRENT=`uname -r | cut -f1 -d '-'`
KERNEL_MAJOR=`echo $KERNEL_CURRENT | cut -f1 -d '.'`
KERNEL_MINOR=`echo $KERNEL_CURRENT | cut -f2 -d '.'`
DRIVER=`lsmod | grep "^rtw"`
PROBLEMS_FOUND=0
FATAL_PROBLEMS=0

# Because the driver IS manually installed on SteamOS even on older kernels -- and could theoretically
# be on other machines -- we'll look for the driver and only check kernel version if the driver isn't
# present.
if [ -z "$DRIVER" ]; then
	if [ $KERNEL_MAJOR -lt 7 ]; then
		echo "PROBLEM:KERNEL: You are on kernel $KERNEL_CURRENT, and must be on kernel 7.2 or later for the driver to be available by default."
		echo ""
		PROBLEMS_FOUND=$((PROBLEMS_FOUND + 1))
	elif [ $KERNEL_MAJOR -eq 7 ] && [ $KERNEL_MINOR -lt 2 ]; then
		echo "PROBLEM:KERNEL: You are on kernel $KERNEL_CURRENT, and must be on kernel 7.2 or later for the driver to be available by default."
		echo ""
		PROBLEMS_FOUND=$((PROBLEMS_FOUND + 1))
	else 
		echo "PROBLEM:DRIVER: While you're on a recent enough kernel, the rtw89 driver appears to be missing and may not have been compiled for your distro."
		echo ""
		PROBLEMS_FOUND=$((PROBLEMS_FOUND + 1))
	fi
fi



# WIFI FUNCTIONALITY CHECKS --------------------------------------------------

WIFI_SOFTBLOCK=`rfkill list wifi | grep 'Soft blocked:' | head -1 | cut -f2 -d ':' | xargs`
WIFI_HARDBLOCK=`rfkill list wifi | grep 'Hard blocked:' | head -1 | cut -f2 -d ':' | xargs`

if [ "$WIFI_SOFTBLOCK" = "yes" ] || [ "$WIFI_HARDBLOCK" = "yes" ]; then
	echo "PROBLEM:WIFI: You have disabled wifi, which will also disable the dongle."
	echo ""
	PROBLEMS_FOUND=$((PROBLEMS_FOUND + 1))
fi



# REGULATORY DOMAIN CHECKS ---------------------------------------------------

REG_DOMAIN=`iw reg get | sed -e '/^$/,$d' | grep '^country'`
REG_COUNTRY=`echo $REG_DOMAIN | cut -f1 -d ':' | cut -f2 -d ' '`
REG_RULESET=`echo $REG_DOMAIN | cut -f2 -d ':' | xargs`
REG_BLOCK=`iw reg get | sed -e '/^$/,$d' | tail -n +3`
REG_FEATURES=""
REG_PASSIVESCAN=""
REG_BANDSIZE=0

while IFS= read -r line || [[ -n $line ]]; do
	BAND=`echo $line | cut -f1 -d ',' | xargs`
	FEATURES=`echo $line | cut -f5- -d ',' | xargs`
	BAND_RANGE=`echo $BAND | tr -d '()'`
	BAND_START=`echo $BAND_RANGE | cut -f1 -d ' ' | xargs`
	BAND_END=`echo $BAND_RANGE | cut -f3 -d ' ' | xargs`

	if [ $BAND_START -le 6999 ] && [ $BAND_END -ge 6000 ]; then
		REG_FEATURES=$FEATURES
		REG_PASSIVESCAN=`echo $REG_FEATURES | grep "PASSIVE-SCAN"`
		REG_BANDSIZE=$((BAND_END-BAND_START))
	fi
done < <(printf '%s' "$REG_BLOCK")

if [ $REG_COUNTRY = "00" ] || [ $REG_RULESET = "DFS-UNSET" ]; then
	echo "PROBLEM:REGDOMAIN: Your regulatory domain is set to $REG_COUNTRY and using the $REG_RULESET rules set. Set an appropriate regulatory domain for your location."
	echo ""
	PROBLEMS_FOUND=$((PROBLEMS_FOUND + 1))
elif [ -z "$REG_FEATURES" ]; then
	echo "PROBLEM:REGDOMAIN: Your regulatory domain is set to $REG_COUNTRY and using the $REG_RULESET rules set, which seems to lack a 6Ghz band;" 
	echo "PROBLEM:REGDOMAIN: an upcoming beta will allow the dongle to work in a non-6Ghz mode, but it will not work for the moment."
	echo "PROBLEM:REGDOMAIN: "
	echo "PROBLEM:REGDOMAIN: If $REG_COUNTRY *is* your appropriate regulatory domain, please *do not* just blithely change your regulatory domain"
	echo "PROBLEM:REGDOMAIN: to US (or something similar)! The current recommended workaround is to use USB tethering." 
	echo "PROBLEM:REGDOMAIN: "
	echo "PROBLEM:REGDOMAIN: Put the headset into developer mode (Settings, System, Enable developer mode) and connect to the PC via USB."
	echo "PROBLEM:REGDOMAIN: "
	echo ""
	PROBLEMS_FOUND=$((PROBLEMS_FOUND + 1))
	FATAL_PROBLEMS=$((FATAL_PROBLEMS + 1))
elif [[ -z $REG_PASSIVESCAN ]]; then
	echo "INFO:REGDOMAIN: Your regulatory domain is set to $REG_COUNTRY and using the $REG_RULESET rules set, which lacks PASSIVE-SCAN. On *some* Linux distros this"
	echo "INFO:REGDOMAIN: may cause problems seeing the headset. But it also might just work!"
	echo "INFO:REGDOMAIN: "
	echo "INFO:REGDOMAIN: If this affects you, this will be addressed with alternative logic in an upcoming beta. Hold tight!" 
	echo "INFO:REGDOMAIN: "
	echo ""
fi



# NETWORKMANAGER IS REQUIRED -------------------------------------------------

NMCLI_EXISTS=`command -v nmcli`
NETWORKMANAGER_RUNNING=`nmcli 2>&1`

if [ -z $NMCLI_EXISTS ]; then
    echo "PROBLEM:NETWORKMANAGER: NetworkManager is required to use the dongle, but it does not appear to be installed. Please install NetworkManager."
	echo ""
	PROBLEMS_FOUND=$((PROBLEMS_FOUND + 1))
elif [ "$NETWORKMANAGER_RUNNING" = "Error: NetworkManager is not running." ]; then
    echo "PROBLEM:NETWORKMANAGER: NetworkManager is required to use the dongle. You appear to have it installed but not running. Please start/enable NetworkManager."
	echo ""
	PROBLEMS_FOUND=$((PROBLEMS_FOUND + 1))
fi



# FIREWALL RULES -------------------------------------------------------------

FIREWALL_ACTIVE=0

if [ -e "`which firewall-cmd`" ]; then
	if [ "`firewall-cmd --state`" = "running" ]; then
		FIREWALL_ACTIVE=1
	fi
elif [ -e "`which ufw`" ]; then
	if [ "`whoami`" = "root" ]; then
		UFW_STATUS=`ufw status numbered | head -1 | cut -f2 -d ' '`
		if [ "$UFW_STATUS" = "active" ]; then
			FIREWALL_ACTIVE=1
		fi
	else
		echo "INFO:FIREWALL: Found ufw (Uncomplicated FireWall) installed, but we aren't root so we can't get firewall status. Skipping check."
		echo ""
	fi	
fi

if [ $FIREWALL_ACTIVE -eq 1 ]; then
	echo "INFO:FIREWALL: "
	echo "INFO:FIREWALL: You appear to have a firewall active on your system, but this script cannot check the rules."
	echo "INFO:FIREWALL: Make sure you have the following ports open, or the Frame and the Steam client won't see each other:"
	echo "INFO:FIREWALL:    TCP: 27036, 27037"
	echo "INFO:FIREWALL:    UDP: 27031, 27036"
	echo "INFO:FIREWALL: In addition, you will need the following ports open for actual VR streaming:"
	echo "INFO:FIREWALL:    UDP: 10400, 10401"
	echo "INFO:FIREWALL: "
	echo "INFO:FIREWALL: It's quite possible you have it running but no real restrictions set, so this may not be a problem!"
	echo "INFO:FIREWALL: "
	echo ""
fi


# VPN ------------------------------------------------------------------------

TAILSCALE_IFACE=`nmcli device status | grep ^tailscale | head -1 | cut -f1 -d ' '`
TAILSCALE_STATE=""
OVPN_IFACE=`nmcli device status | grep ^tun | head -1 | cut -f1 -d ' '`
OVPN_STATE=""

if [ -n "$TAILSCALE_IFACE" ]; then
	TAILSCALE_STATE=`ip link show $TAILSCALE_IFACE | grep 'UP'`
fi

if [ -n "$OVPN_IFACE" ]; then
	OVPN_STATE=`ip link show $OVPN_IFACE | grep 'UP'`
fi

if [ -n "$TAILSCALE_STATE" ]; then
	echo "INFO:VPN: "
	echo "INFO:VPN: You're using Tailscale. If Tailscale is operating in exit-node mode, this can absolutely break"
	echo "INFO:VPN: SteamVR in multiple interesting ways. If Tailscale is operating in overlay mode it SHOULDN'T"
	echo "INFO:VPN: break things, but you may stil want to try temporarily disabling tailscale to check. For more"
	echo "INFO:VPN: info on exit nodes, check https://tailscale.com/docs/features/exit-nodes"
	echo "INFO:VPN: "
	echo ""
fi

if [ -n "$OVPN_STATE" ]; then
	echo "INFO:VPN: "
	echo "INFO:VPN: You're using a VPN of some sort. Depending on the way you have routing set up, it may"
	echo "INFO:VPN: block the dongle from working. To test if this is the case, you can temporarily disable"
	echo "INFO:VPN: your VPN."
	echo "INFO:VPN: "
	echo ""
fi


# SUMMARY --------------------------------------------------------------------

if [ $PROBLEMS_FOUND -eq 0 ]; then
	echo "SUCCESS: None of the most obvious/common problems seem to have turned up!"
elif [ $FATAL_PROBLEMS -gt 0 ]; then
	echo "FAILURE: At least one problem above is technically fatal *at the moment*, and may mean the dongle will simply not work for you until a future beta. You may want to make sure you're on both the SteamOS beta (on Frame), Steam beta (on host), and SteamVR beta (on host) in case this has already been fixed."
else
	echo "FAILURE: The problems above will need to be addressed before the dongle will work."
fi
