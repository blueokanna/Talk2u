#include "MossTtsQnnSession.h"
#include <android/log.h>
#include <jni.h>
#include <array>
#include <algorithm>
#include <cmath>
#include <stdexcept>

namespace {
std::string Path(JNIEnv* env, jstring value) {
    const char* chars = env->GetStringUTFChars(value, nullptr);
    if (!chars) throw std::runtime_error("Missing FER+ path");
    std::string result(chars);
    env->ReleaseStringUTFChars(value, chars);
    return result;
}

struct Classifier {
    Ort::Session session;
    Ort::MemoryInfo memory = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
    std::array<float, 4096> input{};
    std::array<int64_t, 4> shape{1, 1, 64, 64};
    explicit Classifier(Ort::Session&& model) : session(std::move(model)) {}

    std::array<float, 8> predict() {
        auto tensor = Ort::Value::CreateTensor<float>(memory, input.data(), input.size(), shape.data(), shape.size());
        const char* inputs[] = {"Input3"};
        const char* outputs[] = {"Plus692_Output_0"};
        auto result = session.Run(Ort::RunOptions{nullptr}, inputs, &tensor, 1, outputs, 1);
        if (result.front().GetTensorTypeAndShapeInfo().GetElementCount() != 8) throw std::runtime_error("Unexpected FER+ output");
        const float* logits = result.front().GetTensorData<float>();
        const float peak = *std::max_element(logits, logits + 8);
        std::array<float, 8> scores{};
        float total = 0;
        for (size_t i = 0; i < scores.size(); ++i) total += scores[i] = std::exp(logits[i] - peak);
        if (!std::isfinite(total) || total <= 0) throw std::runtime_error("Invalid FER+ scores");
        for (auto& score : scores) score /= total;
        return scores;
    }
};
}

extern "C" JNIEXPORT jlong JNICALL Java_com_blue_talk2u_FerPlus_open(JNIEnv* env, jobject, jstring model, jstring directory, jboolean htp) {
    try {
        Ort::SessionOptions options;
        options.SetIntraOpNumThreads(2);
        auto& runtime = MossTtsQnnSession::SharedEnv();
        const auto dir = Path(env, directory);
        if (htp) {
            auto devices = MossTtsQnnSession::EnsureQnnPlugin(dir);
            options.AppendExecutionProvider_V2(runtime, devices, {{"backend_path",dir + "/libQnnHtp.so"},
                {"enable_htp_fp16_precision","1"}, {"htp_performance_mode","balanced"}, {"offload_graph_io_quantization","0"}});
            options.AddConfigEntry("session.disable_cpu_ep_fallback", "1");
        }
        auto instance = std::make_unique<Classifier>(Ort::Session(runtime, Path(env, model).c_str(), options));
        instance->predict();
        __android_log_print(ANDROID_LOG_INFO, "Talk2UFerPlus", "FER+ warmup completed, backend=%s", htp ? "QNN HTP" : "CPU");
        return reinterpret_cast<jlong>(instance.release());
    } catch (const std::exception& e) { env->ThrowNew(env->FindClass("java/lang/IllegalStateException"), e.what()); return 0; }
}

extern "C" JNIEXPORT jfloatArray JNICALL Java_com_blue_talk2u_FerPlus_predict(JNIEnv* env, jobject, jlong handle, jfloatArray pixels) {
    try {
        auto& model = *reinterpret_cast<Classifier*>(handle);
        if (env->GetArrayLength(pixels) != 4096) throw std::invalid_argument("Expected 64x64 pixels");
        env->GetFloatArrayRegion(pixels, 0, 4096, model.input.data());
        if (env->ExceptionCheck()) return nullptr;
        const auto scores = model.predict();
        auto out = env->NewFloatArray(8);
        if (out) env->SetFloatArrayRegion(out, 0, 8, scores.data());
        return out;
    } catch (const std::exception& e) { env->ThrowNew(env->FindClass("java/lang/IllegalStateException"), e.what()); return nullptr; }
}

extern "C" JNIEXPORT void JNICALL Java_com_blue_talk2u_FerPlus_close(JNIEnv*, jobject, jlong handle) {
    delete reinterpret_cast<Classifier*>(handle);
}
