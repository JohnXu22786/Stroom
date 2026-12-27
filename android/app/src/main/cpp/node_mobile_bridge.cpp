#include <jni.h>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

namespace node {
int Start(int argc, char* argv[]);
}

extern "C" JNIEXPORT jint JNICALL
Java_com_johntsui_stroom_NodeMobileRunner_startNode(
    JNIEnv* env, jobject, jobjectArray arguments, jstring node_path) {
  const char* path = env->GetStringUTFChars(node_path, nullptr);
  setenv("NODE_PATH", path, 1);
  env->ReleaseStringUTFChars(node_path, path);

  const jsize count = env->GetArrayLength(arguments);
  std::vector<std::string> storage;
  storage.reserve(static_cast<size_t>(count));
  for (jsize index = 0; index < count; ++index) {
    auto value = static_cast<jstring>(env->GetObjectArrayElement(arguments, index));
    const char* chars = env->GetStringUTFChars(value, nullptr);
    storage.emplace_back(chars);
    env->ReleaseStringUTFChars(value, chars);
    env->DeleteLocalRef(value);
  }

  size_t total_bytes = 0;
  for (const auto& value : storage) total_bytes += value.size() + 1;
  std::vector<char> argument_buffer(total_bytes);
  std::vector<char*> argv;
  argv.reserve(storage.size());
  char* position = argument_buffer.data();
  for (const auto& value : storage) {
    std::memcpy(position, value.data(), value.size());
    position[value.size()] = '\0';
    argv.push_back(position);
    position += value.size() + 1;
  }
  return node::Start(static_cast<int>(argv.size()), argv.data());
}
