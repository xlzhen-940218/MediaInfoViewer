# Integration test for the GTK3 MediaInfoViewer.
#
#   make -C linux/tests
#   DISPLAY=:0 ./linux/tests/gui_selftest /path/to/media

PKG_CONFIG ?= pkg-config
CXX        ?= g++
TARGET     := gui_selftest
SRC        := gui_selftest.cpp

GTK_CFLAGS := $(shell $(PKG_CONFIG) --cflags gtk+-3.0)
GTK_LIBS   := $(shell $(PKG_CONFIG) --libs gtk+-3.0)

CXXFLAGS   ?= -O2 -std=c++17 -Wall -Wextra

all: $(TARGET)

$(TARGET): $(SRC) ../MediaInfoViewerLinux.cpp
	$(CXX) $(CXXFLAGS) $(GTK_CFLAGS) -o $@ $(SRC) $(GTK_LIBS) -pthread

clean:
	rm -f $(TARGET)

.PHONY: all clean
