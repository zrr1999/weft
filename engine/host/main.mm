// The engine test build's app (docs/chromium-engine.md, step 1): a bare executable that hands the process
// to Chrome's framework through Weft's entry point. Links the framework at launch (see Sources/WeftHelper/main.cc).
extern "C" int WeftEngineMain(int argc, const char** argv);

int main(int argc, const char** argv) {
  return WeftEngineMain(argc, argv);
}
