# MediaInfoViewer - Linux (GTK3) build
#
# Native (amd64) build:
#   make
#
# Cross build for arm64 (Debian multiarch):
#   sudo dpkg --add-architecture arm64
#   sudo apt-get install -y gcc-aarch64-linux-gnu g++-aarch64-linux-gnu \
#                        libgtk-3-dev:arm64
#   make CROSS_COMPILE=aarch64-linux-gnu- \
#        PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig \
#        TARGET=mediainfoviewer-arm64
#
# The Windows build (MediaInfoViewer.sln / MediaInfoViewer/*.vcxproj) is not
# touched by this Makefile in any way.

CROSS_COMPILE ?=
PKG_CONFIG    ?= pkg-config
# NOTE: `CXX ?= ...` would not work here - make already defines CXX with origin
# "default", and ?= only assigns variables whose origin is "undefined".
ifeq ($(origin CXX),default)
CXX := $(CROSS_COMPILE)g++
endif
TARGET        ?= mediainfoviewer
SRC           := MediaInfoViewerLinux.cpp

PKG_NAME      := mediainfoviewer
VERSION       ?= 1.0.0

GTK_CFLAGS    := $(shell $(PKG_CONFIG) --cflags gtk+-3.0)
GTK_LIBS      := $(shell $(PKG_CONFIG) --libs gtk+-3.0)

CXXFLAGS      ?= -O2 -std=c++17 -Wall -Wextra
ALL_CXXFLAGS  := $(CXXFLAGS) $(GTK_CFLAGS)
ALL_LDFLAGS   := $(LDFLAGS)
ALL_LIBS      := $(GTK_LIBS) -pthread

all: $(TARGET)

$(TARGET): $(SRC)
	$(CXX) $(ALL_CXXFLAGS) -o $@ $< $(ALL_LDFLAGS) $(ALL_LIBS)

clean:
	rm -f $(TARGET) mediainfoviewer-arm64

.PHONY: all clean
