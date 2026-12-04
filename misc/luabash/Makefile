
CFLAGS = -O2 -s -fPIC
LDFLAGS += -lm

# ExactBuild does use CXX to link a .so right now
# (this should probably be done in a saner way)
CXX = $(CC)

MODULES = lua bash
include $(addsuffix /Makefile,$(MODULES))
