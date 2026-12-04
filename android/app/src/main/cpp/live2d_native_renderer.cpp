#include <jni.h>

#include <EGL/egl.h>
#include <GLES2/gl2.h>
#include <GLES2/gl2ext.h>
#include <android/asset_manager.h>
#include <android/asset_manager_jni.h>
#include <android/log.h>

#include <CubismDefaultParameterId.hpp>
#include <CubismFramework.hpp>
#include <CubismModelSettingJson.hpp>
#include <Effect/CubismBreath.hpp>
#include <Effect/CubismEyeBlink.hpp>
#include <ICubismAllocator.hpp>
#include <Id/CubismIdManager.hpp>
#include <Math/CubismMatrix44.hpp>
#include <Model/CubismUserModel.hpp>
#include <Motion/ACubismMotion.hpp>
#include <Motion/CubismBreathUpdater.hpp>
#include <Motion/CubismExpressionUpdater.hpp>
#include <Motion/CubismEyeBlinkUpdater.hpp>
#include <Motion/CubismMotion.hpp>
#include <Motion/CubismPhysicsUpdater.hpp>
#include <Motion/CubismPoseUpdater.hpp>
#include <Rendering/OpenGL/CubismOffscreenManager_OpenGLES2.hpp>
#include <Rendering/OpenGL/CubismRenderer_OpenGLES2.hpp>
#include <Rendering/OpenGL/CubismShader_OpenGLES2.hpp>
#include <Type/csmMap.hpp>
#include <Type/csmString.hpp>
#include <Type/csmVector.hpp>

#include "live2d_vulkan_interop.h"

#include <algorithm>
#include <array>
#include <chrono>
#include <cctype>
#include <climits>
#include <cmath>
#include <random>
#include <cstdint>
#include <cstdlib>
#include <fstream>
#include <limits>
#include <memory>
#include <mutex>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

namespace {

namespace Csm = Live2D::Cubism::Framework;
using Csm::ACubismMotion;
using Csm::CubismBreath;
using Csm::CubismFramework;
using Csm::CubismIdHandle;
using Csm::CubismMatrix44;
using Csm::CubismModelSettingJson;
using Csm::CubismMotion;
using Csm::CubismUserModel;
using Csm::csmByte;
using Csm::csmChar;
using Csm::csmFloat32;
using Csm::csmInt32;
using Csm::csmMap;
using Csm::csmSizeInt;
using Csm::csmString;
using Csm::csmUint32;
using Csm::csmVector;
using Csm::Rendering::CubismOffscreenManager_OpenGLES2;
using Csm::Rendering::CubismRenderer_OpenGLES2;
constexpr char kAssetPrefix[] = "asset:///";
constexpr char kFrameworkShaderPrefix[] = "FrameworkShaders/";
constexpr csmInt32 kPriorityIdle = 1;
constexpr csmInt32 kPriorityForce = 3;

bool IsSoftwareRenderer(const char* renderer) {
    if (renderer == nullptr) return true;
    std::string value(renderer);
    std::transform(value.begin(), value.end(), value.begin(), [](unsigned char character) {
        return static_cast<char>(std::tolower(character));
    });
    return value.find("swiftshader") != std::string::npos ||
           value.find("llvmpipe") != std::string::npos ||
           value.find("softpipe") != std::string::npos ||
           value.find("lavapipe") != std::string::npos ||
           value.find("software") != std::string::npos;
}

void GL_APIENTRY GlDebugMessage(
    GLenum,
    GLenum,
    GLuint,
    GLenum severity,
    GLsizei,
    const GLchar* message,
    const void*) {
    __android_log_print(
        severity == GL_DEBUG_SEVERITY_HIGH_KHR ? ANDROID_LOG_ERROR : ANDROID_LOG_WARN,
        "Talk2U.Live2D.GL",
        "%s",
        message == nullptr ? "OpenGL ES debug message is empty" : message);
}

void EnableGlDebugMessages() {
    auto callback = reinterpret_cast<PFNGLDEBUGMESSAGECALLBACKKHRPROC>(
        eglGetProcAddress("glDebugMessageCallbackKHR"));
    if (callback == nullptr) return;
    glEnable(GL_DEBUG_OUTPUT_KHR);
    glEnable(GL_DEBUG_OUTPUT_SYNCHRONOUS_KHR);
    callback(GlDebugMessage, nullptr);
}

class Allocator final : public Csm::ICubismAllocator {
public:
    void* Allocate(const Csm::csmSizeType size) override {
        return std::malloc(size);
    }

    void Deallocate(void* memory) override {
        std::free(memory);
    }

    void* AllocateAligned(
        const Csm::csmSizeType size,
        const Csm::csmUint32 alignment) override {
        const size_t offset = alignment - 1U + sizeof(void*);
        void* allocation = Allocate(size + offset);
        if (allocation == nullptr) return nullptr;
        size_t address = reinterpret_cast<size_t>(allocation) + sizeof(void*);
        const size_t remainder = address % alignment;
        if (remainder != 0U) address += alignment - remainder;
        reinterpret_cast<void**>(address)[-1] = allocation;
        return reinterpret_cast<void*>(address);
    }

    void DeallocateAligned(void* memory) override {
        if (memory != nullptr) Deallocate(static_cast<void**>(memory)[-1]);
    }
};

Allocator allocator;
CubismFramework::Option frameworkOptions;
std::once_flag frameworkOnce;
AAssetManager* frameworkAssets = nullptr;
std::mutex frameworkLogMutex;
std::string frameworkLog;
std::string frameworkAssetFailure;

void SetFrameworkAssetFailure(const std::string& message) {
    std::lock_guard<std::mutex> lock(frameworkLogMutex);
    frameworkAssetFailure = message;
}

csmByte* LoadFrameworkAsset(const std::string path, csmSizeInt* outSize) {
    if (frameworkAssets == nullptr || outSize == nullptr || path.empty()) {
        SetFrameworkAssetFailure("Rejected Cubism shader path: " + path);
        return nullptr;
    }
    const std::string fileName = path.rfind(kFrameworkShaderPrefix, 0) == 0
        ? path.substr(sizeof(kFrameworkShaderPrefix) - 1U)
        : path;
    if (fileName.empty() || fileName.find_first_of("/\\:") != std::string::npos ||
        fileName.size() < 5U ||
        (fileName.compare(fileName.size() - 5U, 5U, ".vert") != 0 &&
         fileName.compare(fileName.size() - 5U, 5U, ".frag") != 0)) {
        SetFrameworkAssetFailure("Rejected Cubism shader asset name: " + fileName);
        return nullptr;
    }
    std::unique_ptr<AAsset, decltype(&AAsset_close)> asset(
        AAssetManager_open(frameworkAssets, fileName.c_str(), AASSET_MODE_BUFFER),
        AAsset_close);
    if (!asset) {
        SetFrameworkAssetFailure("Missing Cubism shader asset: " + fileName);
        return nullptr;
    }
    const off64_t length = AAsset_getLength64(asset.get());
    if (length <= 0 || length > static_cast<off64_t>(INT32_MAX)) {
        SetFrameworkAssetFailure("Invalid Cubism shader asset size: " + fileName);
        return nullptr;
    }
    auto* bytes = new csmByte[static_cast<size_t>(length)];
    size_t offset = 0;
    while (offset < static_cast<size_t>(length)) {
        const int count = AAsset_read(
            asset.get(), bytes + offset, static_cast<size_t>(length) - offset);
        if (count <= 0) {
            delete[] bytes;
            SetFrameworkAssetFailure("Unable to read Cubism shader asset: " + fileName);
            return nullptr;
        }
        offset += static_cast<size_t>(count);
    }
    *outSize = static_cast<csmSizeInt>(length);
    return bytes;
}

void ReleaseFrameworkAsset(csmByte* bytes) {
    delete[] bytes;
}

void LogCubism(const char* message) {
    if (message == nullptr) return;
    {
        std::lock_guard<std::mutex> lock(frameworkLogMutex);
        frameworkLog = message;
    }
    __android_log_write(ANDROID_LOG_WARN, "Talk2U.Live2D", message);
}

std::string LastFrameworkLog() {
    std::lock_guard<std::mutex> lock(frameworkLogMutex);
    if (frameworkAssetFailure.empty()) return frameworkLog;
    if (frameworkLog.empty()) return frameworkAssetFailure;
    return frameworkLog + "; " + frameworkAssetFailure;
}

void EnsureFramework(AAssetManager* assets) {
    if (assets == nullptr) throw std::runtime_error("Android AssetManager is unavailable");
    std::call_once(frameworkOnce, [assets] {
        frameworkAssets = assets;
        frameworkOptions.LogFunction = LogCubism;
        frameworkOptions.LoggingLevel = CubismFramework::Option::LogLevel_Warning;
        frameworkOptions.LoadFileFunction = LoadFrameworkAsset;
        frameworkOptions.ReleaseBytesFunction = ReleaseFrameworkAsset;
        if (!CubismFramework::StartUp(&allocator, &frameworkOptions)) {
            throw std::runtime_error("Cubism Framework startup failed");
        }
        CubismFramework::Initialize();
        if (!CubismFramework::IsInitialized()) {
            throw std::runtime_error("Cubism Framework initialization failed");
        }
    });
}

std::string JStringToUtf8(JNIEnv* environment, jstring value) {
    if (value == nullptr) return {};
    jclass stringClass = environment->FindClass("java/lang/String");
    jmethodID getBytes = environment->GetMethodID(
        stringClass, "getBytes", "(Ljava/lang/String;)[B");
    jstring charset = environment->NewStringUTF("UTF-8");
    auto bytes = static_cast<jbyteArray>(
        environment->CallObjectMethod(value, getBytes, charset));
    environment->DeleteLocalRef(charset);
    environment->DeleteLocalRef(stringClass);
    if (bytes == nullptr) return {};
    const jsize length = environment->GetArrayLength(bytes);
    std::string output(static_cast<size_t>(length), '\0');
    environment->GetByteArrayRegion(
        bytes, 0, length, reinterpret_cast<jbyte*>(output.data()));
    environment->DeleteLocalRef(bytes);
    return output;
}

jstring Utf8ToJString(JNIEnv* environment, const std::string& value) {
    jbyteArray bytes = environment->NewByteArray(static_cast<jsize>(value.size()));
    environment->SetByteArrayRegion(
        bytes,
        0,
        static_cast<jsize>(value.size()),
        reinterpret_cast<const jbyte*>(value.data()));
    jclass stringClass = environment->FindClass("java/lang/String");
    jmethodID constructor = environment->GetMethodID(
        stringClass, "<init>", "([BLjava/lang/String;)V");
    jstring charset = environment->NewStringUTF("UTF-8");
    auto output = static_cast<jstring>(
        environment->NewObject(stringClass, constructor, bytes, charset));
    environment->DeleteLocalRef(charset);
    environment->DeleteLocalRef(stringClass);
    environment->DeleteLocalRef(bytes);
    return output;
}

void Throw(JNIEnv* environment, const std::string& message) {
    if (environment->ExceptionCheck()) return;
    jclass type = environment->FindClass("java/lang/IllegalStateException");
    if (type != nullptr) environment->ThrowNew(type, message.c_str());
}

std::string JsonEscape(const char* raw) {
    const std::string value = raw == nullptr ? "" : raw;
    std::ostringstream output;
    for (const unsigned char character : value) {
        switch (character) {
            case '"': output << "\\\""; break;
            case '\\': output << "\\\\"; break;
            case '\b': output << "\\b"; break;
            case '\f': output << "\\f"; break;
            case '\n': output << "\\n"; break;
            case '\r': output << "\\r"; break;
            case '\t': output << "\\t"; break;
            default:
                if (character < 0x20U) {
                    constexpr char digits[] = "0123456789abcdef";
                    output << "\\u00" << digits[(character >> 4U) & 0x0fU]
                           << digits[character & 0x0fU];
                } else {
                    output << character;
                }
        }
    }
    return output.str();
}

bool IsSafeRelativePath(const std::string& value) {
    if (value.empty() || value.front() == '/' || value.front() == '\\' ||
        value.find(':') != std::string::npos || value.find('\0') != std::string::npos) {
        return false;
    }
    size_t start = 0;
    while (start <= value.size()) {
        const size_t end = value.find_first_of("/\\", start);
        const std::string part = value.substr(start, end - start);
        if (part == "..") return false;
        if (end == std::string::npos) break;
        start = end + 1;
    }
    return true;
}

class ModelSource {
public:
    ModelSource(AAssetManager* assets, std::string modelPath, std::string resourceRoot)
        : assets_(assets), asset_(modelPath.rfind(kAssetPrefix, 0) == 0),
          resourcePrefix_(std::move(resourceRoot) + "/") {
        if (asset_) modelPath.erase(0, sizeof(kAssetPrefix) - 1U);
        if (modelPath.empty()) throw std::invalid_argument("Live2D model path is empty");
        const size_t separator = modelPath.find_last_of("/\\");
        root_ = separator == std::string::npos ? "" : modelPath.substr(0, separator + 1U);
        setting_ = separator == std::string::npos ? modelPath : modelPath.substr(separator + 1U);
        if (asset_) {
            if (!IsSafeRelativePath(modelPath)) {
                throw std::invalid_argument("Live2D asset path is unsafe");
            }
            root_ = "flutter_assets/" + root_;
        }
    }

    std::vector<csmByte> ReadSetting() const {
        return Read(setting_);
    }

    std::string Resolve(const std::string& relative) const {
        if (asset_) {
            if (!IsSafeRelativePath(relative)) throw std::invalid_argument("Live2D asset path is unsafe");
            return root_ + relative;
        }
        if (relative.empty() || relative.front() == '/' || relative.find_first_of("\\:") != std::string::npos ||
            relative.find('\0') != std::string::npos) {
            throw std::invalid_argument("Live2D model contains an unsafe relative path");
        }
        char resolved[PATH_MAX];
        if (!realpath((root_ + relative).c_str(), resolved)) {
            throw std::runtime_error("Live2D file is missing: " + relative);
        }
        const std::string path(resolved);
        if (path.compare(0, resourcePrefix_.size(), resourcePrefix_) != 0) {
            throw std::invalid_argument("Live2D resource is outside its model package");
        }
        return path;
    }

    bool IsAsset() const { return asset_; }

    std::vector<csmByte> Read(const std::string& relative) const {
        const std::string path = Resolve(relative);
        if (asset_) return ReadAsset(path);
        return ReadFile(path);
    }

private:
    std::vector<csmByte> ReadAsset(const std::string& path) const {
        if (assets_ == nullptr) throw std::runtime_error("Android AssetManager is unavailable");
        std::unique_ptr<AAsset, decltype(&AAsset_close)> asset(
            AAssetManager_open(assets_, path.c_str(), AASSET_MODE_BUFFER),
            AAsset_close);
        if (!asset) throw std::runtime_error("Live2D asset is missing: " + path);
        const off64_t length = AAsset_getLength64(asset.get());
        if (length <= 0 || length > static_cast<off64_t>(UINT32_MAX)) {
            throw std::runtime_error("Live2D asset size is invalid: " + path);
        }
        std::vector<csmByte> bytes(static_cast<size_t>(length));
        size_t offset = 0;
        while (offset < bytes.size()) {
            const int count = AAsset_read(
                asset.get(), bytes.data() + offset, bytes.size() - offset);
            if (count <= 0) throw std::runtime_error("Live2D asset read failed: " + path);
            offset += static_cast<size_t>(count);
        }
        return bytes;
    }

    static std::vector<csmByte> ReadFile(const std::string& path) {
        std::ifstream input(path, std::ios::binary | std::ios::ate);
        if (!input) throw std::runtime_error("Live2D file is missing: " + path);
        const std::streamsize length = input.tellg();
        if (length <= 0 || length > static_cast<std::streamsize>(UINT32_MAX)) {
            throw std::runtime_error("Live2D file size is invalid: " + path);
        }
        input.seekg(0, std::ios::beg);
        std::vector<csmByte> bytes(static_cast<size_t>(length));
        if (!input.read(reinterpret_cast<char*>(bytes.data()), length)) {
            throw std::runtime_error("Live2D file read failed: " + path);
        }
        return bytes;
    }

    AAssetManager* assets_;
    bool asset_;
    std::string resourcePrefix_;
    std::string root_;
    std::string setting_;
};

class NativeModel final : public CubismUserModel {
    struct TouchRegion {
        std::string name;
        float left, bottom, right, top;
    };

    struct HitMesh {
        int drawable;
        std::string name;
        std::vector<std::pair<float, float>> restCoordinates;
        std::vector<TouchRegion> regions;
        bool visibleOnly = false;
    };

public:
    explicit NativeModel(ModelSource source) : source_(std::move(source)) {
        LoadContent();
        for (int d = 0; d < _model->GetDrawableCount(); ++d) {
            if (_model->GetDrawableOpacity(d) < 0.01F || !_model->GetDrawableDynamicFlagIsVisible(d)) continue;
            const auto* vertices = _model->GetDrawableVertexPositions(d);
            for (int i = 0; i < _model->GetDrawableVertexCount(d); ++i) {
                artLeft_ = std::min(artLeft_, vertices[i].X);
                artRight_ = std::max(artRight_, vertices[i].X);
                artBottom_ = std::min(artBottom_, vertices[i].Y);
                artTop_ = std::max(artTop_, vertices[i].Y);
            }
        }
    }

    ~NativeModel() override {
        ReleaseGraphics();
        ACubismMotion::Delete(neutralExpression_);
        for (auto& item : motions_) ACubismMotion::Delete(item.second);
        for (auto& item : expressions_) ACubismMotion::Delete(item.second);
    }

    void CreateGraphics(JNIEnv* env, jobject loader, csmUint32 width, csmUint32 height) {
        ReleaseGraphics();
        CreateRenderer(std::max<csmUint32>(1U, width), std::max<csmUint32>(1U, height));
        auto* renderer = GetRenderer<CubismRenderer_OpenGLES2>();
        if (renderer == nullptr) throw std::runtime_error("Cubism OpenGL ES renderer creation failed");
        renderer->IsPremultipliedAlpha(true);
        GLint maximumTextureSize = 0;
        glGetIntegerv(GL_MAX_TEXTURE_SIZE, &maximumTextureSize);
        jclass type = env->GetObjectClass(loader);
        const jmethodID upload = env->GetMethodID(type, "upload", "(Ljava/lang/String;ZII)J");
        env->DeleteLocalRef(type);
        if (!upload) throw std::runtime_error("Live2D texture loader unavailable");
        textures_.reserve(setting_->GetTextureCount());
        for (csmInt32 i = 0; i < setting_->GetTextureCount(); ++i) {
            const char* file = setting_->GetTextureFileName(i);
            if (!file || !*file) continue;
            const auto path = source_.Resolve(file);
            while (glGetError() != GL_NO_ERROR) {}
            GLuint texture = 0;
            glGenTextures(1, &texture);
            textures_.push_back(texture);
            glBindTexture(GL_TEXTURE_2D, texture);
            glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
            jstring name = Utf8ToJString(env, path);
            const jlong bytes = env->CallLongMethod(loader, upload, name,
                static_cast<jboolean>(source_.IsAsset()), maximumTextureSize,
                static_cast<jint>(std::max(width, height)));
            env->DeleteLocalRef(name);
            if (env->ExceptionCheck()) throw std::runtime_error("Live2D texture decode failed: " + path);
            glGenerateMipmap(GL_TEXTURE_2D);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
            const GLenum error = glGetError();
            if (texture == 0 || error != GL_NO_ERROR) {
                throw std::runtime_error("Live2D texture upload failed: " + path);
            }
            textureBaseBytes_ += bytes;
            renderer->BindTexture(i, texture);
        }
        glBindTexture(GL_TEXTURE_2D, 0);
    }

    void ReleaseGraphics() {
        textureBaseBytes_ = 0;
        if (!textures_.empty()) {
            glDeleteTextures(static_cast<GLsizei>(textures_.size()), textures_.data());
            textures_.clear();
        }
        DeleteRenderer();
    }

    void Resize(csmUint32 width, csmUint32 height) {
        SetRenderTargetSize(width, height);
        const float displayRatio = static_cast<float>(height) / width;
        projection_.LoadIdentity();
        if (artRight_ > artLeft_ && artTop_ > artBottom_) {
            // Fit the art around the character's authored head axis. Accessories
            // affect scale but cannot displace the face from the stage center.
            const float centerX = std::isfinite(headCenterX_)
                ? std::clamp(headCenterX_, artLeft_, artRight_) : (artLeft_ + artRight_) * 0.5F;
            const float halfWidth = std::max(centerX - artLeft_, artRight_ - centerX);
            const float sx = 0.95F * std::min(1.0F / halfWidth, 2.0F * displayRatio / (artTop_ - artBottom_));
            const float sy = sx / displayRatio;
            projection_.Scale(sx, sy);
            projection_.Translate(-centerX * sx, -0.5F * (artTop_ + artBottom_) * sy);
        } else {
            _modelMatrix->SetWidth(2.0F * std::min(1.0F, displayRatio * _model->GetCanvasWidth() / _model->GetCanvasHeight()));
            projection_.Scale(1.0F, 1.0F / displayRatio);
            projection_.MultiplyByMatrix(_modelMatrix);
        }
        GetRenderer<CubismRenderer_OpenGLES2>()->SetMvpMatrix(&projection_);
    }

    void Update(csmFloat32 deltaTime) {
        motionOwnsBlink_ = false;
        const float mouthTarget = speaking_ ? mouth_ : 0.0F;
        const float jawSpeed = mouthTarget > jaw_ ? 62.0F : 48.0F;
        jaw_ += (mouthTarget - jaw_) * (1.0F - std::exp(-deltaTime * jawSpeed));
        const float blendSpeed = speaking_ ? 48.0F : 15.0F;
        speechWeight_ += ((speaking_ ? 1.0F : 0.0F) - speechWeight_) * (1.0F - std::exp(-deltaTime * blendSpeed));
        _model->LoadParameters();
        if (!reducedMotion_) {
            idleTime_ += deltaTime;
            speechEnergy_ += (mouthTarget - speechEnergy_) * (1.0F - std::exp(-deltaTime * 5.5F));
            if (_motionManager->IsFinished()) StartMotion("Idle", 0, kPriorityIdle);
            motionOwnsBlink_ = _motionManager->UpdateMotion(_model, deltaTime) && !naturalBlink_;
            _model->SaveParameters();
            if (headMotionScale_ < 1.0F && activeMotionGroup_ != "Dance") {
                // Scale the authored pose once, outside the saved motion basis.
                for (auto index : {angleXIndex_, angleYIndex_, angleZIndex_, bodyAngleXIndex_, bodyAngleZIndex_}) {
                    if (index < 0) continue;
                    _model->MultiplyParameterValue(index, headMotionScale_);
                }
            }
            ApplyProceduralMotion(deltaTime);
            ApplyGaze(deltaTime);
        }
        if (naturalBlink_) {
            // This mode replaces authored eyelid curves while retaining expression weights.
            for (csmUint32 i = 0; i < eyeBlinkIds_.GetSize(); ++i) {
                _model->SetParameterValue(eyeBlinkIds_[i], 1.0F);
            }
        }
        if (!reducedMotion_) {
            _updateScheduler.OnLateUpdate(_model, deltaTime);
            if (naturalBlink_) ApplyBlink();
            if (expressionRemaining_ > 0 && (expressionRemaining_ -= deltaTime) <= 0) ResetExpression();
        }
        const float weight = reducedMotion_ ? (speaking_ ? 1.0F : 0.0F) : speechWeight_;
        if (weight > 0.001F) {
            for (const auto index : lipSyncIndices_) {
                _model->SetParameterValue(index, reducedMotion_ ? mouthTarget : jaw_, weight);
            }
        }
        _model->Update();
    }

    void Draw() {
        GetRenderer<CubismRenderer_OpenGLES2>()->DrawModel();
    }

    std::string HitTest(float screenX, float screenY) {
        const float x = projection_.InvertTransformX(2 * screenX - 1);
        const float y = projection_.InvertTransformY(1 - 2 * screenY);
        for (const auto& mesh : hitMeshes_) {
            if (mesh.visibleOnly && (!_model->GetDrawableDynamicFlagIsVisible(mesh.drawable) ||
                _model->GetDrawableOpacity(mesh.drawable) < 0.15F)) continue;
            const auto* vertices = _model->GetDrawableVertexPositions(mesh.drawable);
            const auto* indices = _model->GetDrawableVertexIndices(mesh.drawable);
            const int count = _model->GetDrawableVertexIndexCount(mesh.drawable);
            for (int i = 0; i + 2 < count; i += 3) {
                const auto ia = indices[i], ib = indices[i + 1], ic = indices[i + 2];
                const auto a = vertices[ia], b = vertices[ib], c = vertices[ic];
                const auto cross = [x, y](auto p, auto q) {
                    return (q.X - p.X) * (y - p.Y) - (q.Y - p.Y) * (x - p.X);
                };
                const float ab = cross(a, b), bc = cross(b, c), ca = cross(c, a);
                const float total = ab + bc + ca;
                if (std::abs(total) < 1e-9F ||
                    !((ab >= 0 && bc >= 0 && ca >= 0) || (ab <= 0 && bc <= 0 && ca <= 0))) continue;
                // Interpolate in the original hit mesh, so authored subregions
                // follow bends and rotation even while a motion is playing.
                if (!mesh.regions.empty()) {
                    const auto& rest = mesh.restCoordinates;
                    const float u = (bc * rest[ia].first + ca * rest[ib].first + ab * rest[ic].first) / total;
                    const float v = (bc * rest[ia].second + ca * rest[ib].second + ab * rest[ic].second) / total;
                    for (const auto& region : mesh.regions) {
                        if (u >= region.left && u <= region.right && v >= region.bottom && v <= region.top) {
                            return region.name;
                        }
                    }
                }
                return mesh.name;
            }
        }
        return "";
    }

    bool StartMotion(const std::string& group, csmInt32 index, csmInt32 priority) {
        const auto item = motions_.find(MotionKey(group, index));
        if (item == motions_.end()) return false;
        if (!_motionManager->IsFinished() && activeMotionGroup_ == group && activeMotionIndex_ == index &&
            (group == "Idle" || idleTime_ - lastMotionStart_ < 0.30F)) return true;
        if (priority == kPriorityForce) {
            _motionManager->SetReservePriority(priority);
        } else if (!_motionManager->ReserveMotion(priority)) {
            return false;
        }
        _motionManager->StartMotionPriority(item->second, false, priority);
        activeMotionGroup_ = group;
        activeMotionIndex_ = index;
        lastMotionStart_ = idleTime_;
        return true;
    }

    bool SetExpression(const std::string& name) {
        const auto item = expressions_.find(name);
        if (item == expressions_.end()) return false;
        if (activeExpression_ != item->second) _expressionManager->StartMotion(item->second, false);
        activeExpression_ = item->second;
        expressionRemaining_ = 4.2F;
        return true;
    }

    void ResetExpression() {
        if (activeExpression_ && neutralExpression_) _expressionManager->StartMotion(neutralExpression_, false);
        activeExpression_ = nullptr;
        expressionRemaining_ = 0;
    }

    void SetReducedMotion(bool value) { reducedMotion_ = value; }

    void SetGaze(float x, float y, bool tracking) {
        tracking_ = tracking;
        gazeTargetX_ = std::isfinite(x) ? std::clamp(x, -1.0F, 1.0F) : 0.0F;
        gazeTargetY_ = std::isfinite(y) ? std::clamp(y, -1.0F, 1.0F) : 0.0F;
    }

    void SetMouth(float value) {
        mouth_ = std::isfinite(value) ? std::clamp(value, 0.0F, 1.0F) : 0.0F;
    }

    void SetSpeaking(bool value) {
        speaking_ = value;
        if (!value) mouth_ = 0.0F;
    }

    std::string LipSyncJson() const {
        std::ostringstream output;
        output << '[';
        for (csmUint32 index = 0; index < lipSyncIds_.GetSize(); ++index) {
            if (index != 0) output << ',';
            output << '"' << JsonEscape(lipSyncIds_[index]->GetString().GetRawString()) << '"';
        }
        output << ']';
        return output.str();
    }

    void SetAttention(int phase) {
        if (attentionPhase_ == phase) return;
        attentionPhase_ = phase;
        attentionSince_ = idleTime_;
        nextGlance_ = idleTime_;
    }

    std::string NaturalCapabilities() const {
        std::ostringstream output;
        output << std::boolalpha << "{\"eyeBlink\":" << (_eyeBlink != nullptr)
               << ",\"breath\":" << (_breath != nullptr) << ",\"physics\":" << (_physics != nullptr)
               << ",\"pose\":" << (_pose != nullptr) << ",\"lipSync\":" << (lipSyncIds_.GetSize() > 0) << '}';
        return output.str();
    }

    std::string PerformanceState() const {
        std::ostringstream output;
        output << "{\"motionGroup\":\"" << JsonEscape(activeMotionGroup_.c_str())
               << "\",\"textureBaseBytes\":" << textureBaseBytes_
               << ",\"headYaw\":" << _model->GetParameterValue(angleXIndex_)
               << ",\"headRoll\":" << _model->GetParameterValue(angleZIndex_)
               << ",\"eyeOpen\":" << (eyeBlinkIds_.GetSize() ? _model->GetParameterValue(eyeBlinkIds_[0]) : 0.0F)
               << ",\"mouthOpen\":" << (lipSyncIds_.GetSize() > 0 ? _model->GetParameterValue(lipSyncIds_[0]) : 0.0F)
               << '}';
        return output.str();
    }

private:
    void LoadHitMeshes() {
        _model->Update();
        // Many models only author hit areas for the head and torso. Use the
        // animated art itself for limbs so taps in empty space pass through.
        std::vector<HitMesh> bodyFallback;
        float legBottom = std::numeric_limits<float>::max();
        float legTop = -legBottom;
        for (int d = 0; d < _model->GetDrawableCount(); ++d) {
            bool authored = false;
            for (int i = 0; i < setting_->GetHitAreasCount(); ++i) {
                if (setting_->GetHitAreaId(i) == _model->GetDrawableId(d)) { authored = true; break; }
            }
            if (authored) continue;
            const int part = _model->GetDrawableParentPartIndex(d);
            if (part < 0) continue;
            std::string label = _model->GetPartId(part)->GetString().GetRawString();
            std::transform(label.begin(), label.end(), label.begin(), [](unsigned char c) { return std::tolower(c); });
            const auto has = [&](const char* word) { return label.find(word) != std::string::npos; };
            const char* region = has("foot") || has("shoe") ? "foot" : has("leg") ? "leg" :
                has("hand") || has("arml") || has("armr") ? "hand" :
                has("face") || has("head") ? "head" : has("skirt") || has("body") ? "body" : nullptr;
            if (!region) continue;
            HitMesh mesh{d, region, {}, {}, true};
            if (mesh.name == "head" || mesh.name == "body") {
                bodyFallback.push_back(std::move(mesh));
                continue;
            }
            if (mesh.name == "leg") {
                const auto* vertices = _model->GetDrawableVertexPositions(d);
                for (int i = 0; i < _model->GetDrawableVertexCount(d); ++i) {
                    legBottom = std::min(legBottom, vertices[i].Y);
                    legTop = std::max(legTop, vertices[i].Y);
                    mesh.restCoordinates.emplace_back(0, vertices[i].Y);
                }
            }
            hitMeshes_.push_back(std::move(mesh));
        }
        for (auto& mesh : hitMeshes_) {
            if (mesh.name == "leg" && legTop > legBottom) {
                mesh.regions.push_back({"foot", -1, legBottom, 1, legBottom + (legTop - legBottom) * 0.2F});
            }
        }
        auto& areas = setting_->GetJsonPointer()->GetRoot()["HitAreas"];
        for (int i = 0; i < setting_->GetHitAreasCount(); ++i) {
            const auto id = setting_->GetHitAreaId(i);
            const int drawable = _model->GetDrawableIndex(id);
            if (drawable < 0) continue;
            const char* name = setting_->GetHitAreaName(i);
            std::string label = name && *name ? name : id->GetString().GetRawString();
            std::transform(label.begin(), label.end(), label.begin(), [](unsigned char ch) { return std::tolower(ch); });
            HitMesh mesh{drawable, "body", {}, {}};
            for (const char* region : {"head", "chest", "pelvis", "hand", "leg", "foot"}) {
                if (label.find(region) != std::string::npos) mesh.name = region;
            }
            auto& regions = areas[i]["Talk2uRegions"];
            for (int j = 0; regions.IsArray() && j < regions.GetSize(); ++j) {
                auto& entry = regions[j];
                auto& bounds = entry["Bounds"];
                if (!entry["Name"].IsString() || !bounds.IsArray() || bounds.GetSize() != 4) continue;
                mesh.regions.push_back({entry["Name"].GetRawString(), bounds[0].ToFloat(), bounds[1].ToFloat(),
                    bounds[2].ToFloat(), bounds[3].ToFloat()});
            }
            const int count = _model->GetDrawableVertexCount(drawable);
            if (count <= 0) continue;
            if (mesh.name == "head" && !std::isfinite(headCenterX_)) {
                const auto* points = _model->GetDrawableVertexPositions(drawable);
                const auto bounds = std::minmax_element(points, points + count,
                    [](const auto& a, const auto& b) { return a.X < b.X; });
                headCenterX_ = (bounds.first->X + bounds.second->X) * 0.5F;
            }
            if (!mesh.regions.empty()) {
                const auto* points = _model->GetDrawableVertexPositions(drawable);
                auto low = points[0], high = points[0];
                for (int k = 1; k < count; ++k) {
                    low.X = std::min(low.X, points[k].X); high.X = std::max(high.X, points[k].X);
                    low.Y = std::min(low.Y, points[k].Y); high.Y = std::max(high.Y, points[k].Y);
                }
                for (int k = 0; k < count; ++k) {
                    mesh.restCoordinates.emplace_back((points[k].X - low.X) / std::max(1e-6F, high.X - low.X),
                        (points[k].Y - low.Y) / std::max(1e-6F, high.Y - low.Y));
                }
            }
            hitMeshes_.push_back(std::move(mesh));
        }
        for (auto& mesh : bodyFallback) hitMeshes_.push_back(std::move(mesh));
    }

    static std::string MotionKey(const std::string& group, csmInt32 index) {
        return group + '\x1f' + std::to_string(index);
    }

    void LoadContent() {
        {
            const auto bytes = source_.ReadSetting();
            setting_ = std::make_unique<CubismModelSettingJson>(bytes.data(), static_cast<csmSizeInt>(bytes.size()));
        }
        if (!setting_->GetJsonPointer()) {
            throw std::runtime_error("Cubism could not parse model3.json");
        }
        const char* modelFile = setting_->GetModelFileName();
        if (modelFile == nullptr || *modelFile == '\0') {
            throw std::runtime_error("Live2D model3.json has no Moc file");
        }
        {
            const auto moc = source_.Read(modelFile);
            LoadModel(moc.data(), static_cast<csmSizeInt>(moc.size()), true);
        }
        if (_model == nullptr || _modelMatrix == nullptr) {
            throw std::runtime_error("Cubism Core rejected the Moc file");
        }
        LoadHitMeshes();

        if (setting_->GetExpressionCount() > 0) {
            constexpr char neutral[] = R"({"Type":"Live2D Expression","FadeInTime":0.32,"FadeOutTime":0.32,"Parameters":[]})";
            neutralExpression_ = LoadExpression(reinterpret_cast<const csmByte*>(neutral), sizeof(neutral) - 1, "neutral");
        }
        for (csmInt32 index = 0; index < setting_->GetExpressionCount(); ++index) {
            const char* name = setting_->GetExpressionName(index);
            const char* file = setting_->GetExpressionFileName(index);
            if (name == nullptr || file == nullptr || *file == '\0') continue;
            const std::vector<csmByte> bytes = source_.Read(file);
            ACubismMotion* expression = LoadExpression(
                bytes.data(), static_cast<csmSizeInt>(bytes.size()), name);
            if (expression != nullptr) expressions_.emplace(name, expression);
        }
        if (!expressions_.empty()) {
            _updateScheduler.AddUpdatableList(
                CSM_NEW Csm::CubismExpressionUpdater(*_expressionManager));
        }

        const char* physics = setting_->GetPhysicsFileName();
        if (physics != nullptr && *physics != '\0') {
            const std::vector<csmByte> bytes = source_.Read(physics);
            LoadPhysics(bytes.data(), static_cast<csmSizeInt>(bytes.size()));
            if (_physics != nullptr) {
                _updateScheduler.AddUpdatableList(CSM_NEW Csm::CubismPhysicsUpdater(*_physics));
            }
        }

        const char* pose = setting_->GetPoseFileName();
        if (pose != nullptr && *pose != '\0') {
            const std::vector<csmByte> bytes = source_.Read(pose);
            LoadPose(bytes.data(), static_cast<csmSizeInt>(bytes.size()));
            if (_pose != nullptr) {
                _updateScheduler.AddUpdatableList(CSM_NEW Csm::CubismPoseUpdater(*_pose));
            }
        }

        auto& root = setting_->GetJsonPointer()->GetRoot();
        naturalBlink_ = root["Talk2uNaturalBlink"].ToBoolean(false);
        headMotionScale_ = std::clamp(root["Talk2uHeadMotionScale"].ToFloat(1.0F), 0.0F, 1.0F);
        if (!naturalBlink_ && setting_->GetEyeBlinkParameterCount() > 0) {
            _eyeBlink = Csm::CubismEyeBlink::Create(setting_.get());
            _updateScheduler.AddUpdatableList(
                CSM_NEW Csm::CubismEyeBlinkUpdater(motionOwnsBlink_, *_eyeBlink));
        }

        _breath = CubismBreath::Create();
        csmVector<CubismBreath::BreathParameterData> breath;
        auto* ids = CubismFramework::GetIdManager();
        breath.PushBack({ids->GetId(Csm::DefaultParameterId::ParamAngleX), 0.0F, 15.0F * headMotionScale_, 6.5345F, 0.5F});
        breath.PushBack({ids->GetId(Csm::DefaultParameterId::ParamAngleY), 0.0F, 8.0F * headMotionScale_, 3.5345F, 0.5F});
        breath.PushBack({ids->GetId(Csm::DefaultParameterId::ParamAngleZ), 0.0F, 10.0F * headMotionScale_, 5.5345F, 0.5F});
        breath.PushBack({ids->GetId(Csm::DefaultParameterId::ParamBodyAngleX), 0.0F, 4.0F, 15.5345F, 0.5F});
        breath.PushBack({ids->GetId(Csm::DefaultParameterId::ParamBreath), 0.5F, 0.5F, 3.2345F, 0.5F});
        _breath->SetParameters(breath);
        _updateScheduler.AddUpdatableList(CSM_NEW Csm::CubismBreathUpdater(*_breath));

        const char* userData = setting_->GetUserDataFile();
        if (userData != nullptr && *userData != '\0') {
            const std::vector<csmByte> bytes = source_.Read(userData);
            LoadUserData(bytes.data(), static_cast<csmSizeInt>(bytes.size()));
        }

        for (csmInt32 index = 0; index < setting_->GetEyeBlinkParameterCount(); ++index) {
            eyeBlinkIds_.PushBack(setting_->GetEyeBlinkParameterId(index));
        }
        for (csmInt32 index = 0; index < setting_->GetLipSyncParameterCount(); ++index) {
            const auto id = setting_->GetLipSyncParameterId(index);
            const auto parameter = _model->GetParameterIndex(id);
            if (parameter >= _model->GetParameterCount()) continue;
            lipSyncIds_.PushBack(id);
            lipSyncIndices_.push_back(parameter);
        }
        if (lipSyncIndices_.empty()) {
            const auto id = ids->GetId(Csm::DefaultParameterId::ParamMouthOpenY);
            const auto parameter = ParameterIndex(Csm::DefaultParameterId::ParamMouthOpenY);
            if (parameter >= 0) {
                lipSyncIds_.PushBack(id);
                lipSyncIndices_.push_back(parameter);
            }
        }

        csmMap<csmString, csmFloat32> layout;
        setting_->GetLayoutMap(layout);
        _modelMatrix->SetupFromLayout(layout);
        _model->SaveParameters();

        angleXIndex_ = ParameterIndex(Csm::DefaultParameterId::ParamAngleX);
        angleYIndex_ = ParameterIndex(Csm::DefaultParameterId::ParamAngleY);
        angleZIndex_ = ParameterIndex(Csm::DefaultParameterId::ParamAngleZ);
        bodyAngleXIndex_ = ParameterIndex(Csm::DefaultParameterId::ParamBodyAngleX);
        bodyAngleZIndex_ = ParameterIndex(Csm::DefaultParameterId::ParamBodyAngleZ);
        eyeBallXIndex_ = ParameterIndex(Csm::DefaultParameterId::ParamEyeBallX);
        eyeBallYIndex_ = ParameterIndex(Csm::DefaultParameterId::ParamEyeBallY);

        for (csmInt32 groupIndex = 0; groupIndex < setting_->GetMotionGroupCount(); ++groupIndex) {
            const char* group = setting_->GetMotionGroupName(groupIndex);
            if (group == nullptr) continue;
            for (csmInt32 index = 0; index < setting_->GetMotionCount(group); ++index) {
                const char* file = setting_->GetMotionFileName(group, index);
                if (file == nullptr || *file == '\0') continue;
                const std::vector<csmByte> bytes = source_.Read(file);
                CubismMotion* motion = static_cast<CubismMotion*>(LoadMotion(
                    bytes.data(),
                    static_cast<csmSizeInt>(bytes.size()),
                    nullptr,
                    nullptr,
                    nullptr,
                    setting_.get(),
                    group,
                    index,
                    true));
                if (motion == nullptr) continue;
                motion->SetEffectIds(eyeBlinkIds_, lipSyncIds_);
                motions_.emplace(MotionKey(group, index), motion);
            }
        }
        _motionManager->StopAllMotions();
        _updateScheduler.SortUpdatableList();
        _initialized = true;
    }

    csmInt32 ParameterIndex(const csmChar* id) const {
        const auto index = _model->GetParameterIndex(
            CubismFramework::GetIdManager()->GetId(id));
        return index < _model->GetParameterCount() ? index : -1;
    }

    void AddParameter(csmInt32 index, csmFloat32 value) const {
        if (index >= 0 && value != 0.0F) {
            _model->AddParameterValue(index, value);
        }
    }

    float MotionVariation() {
        return std::generate_canonical<float, 16>(motionRandom_);
    }

    void ApplyProceduralMotion(float deltaTime) {
        const csmFloat32 t = idleTime_;
        const bool listening = attentionPhase_ == 1 && !speaking_;
        const bool thinking = attentionPhase_ == 2 && !speaking_;
        if (t >= nextGlance_) {
            const float spread = thinking ? 0.26F : listening ? 0.08F : 0.14F;
            glanceTargetX_ = (2.0F * MotionVariation() - 1.0F) * spread;
            glanceTargetY_ = (MotionVariation() - 0.5F) * spread;
            if (thinking) glanceTargetY_ += 0.10F;
            nextGlance_ = t + 1.3F + 2.4F * MotionVariation();
        }
        const float eyes = 1.0F - std::exp(-deltaTime * 20.0F);
        const float posture = 1.0F - std::exp(-deltaTime * 3.5F);
        glanceX_ += (glanceTargetX_ - glanceX_) * eyes;
        glanceY_ += (glanceTargetY_ - glanceY_) * eyes;
        headDrift_ += (glanceX_ - headDrift_) * posture;
        const float listeningAge = std::clamp((t - attentionSince_ - 0.16F) / 0.68F, 0.0F, 1.0F);
        const float nodTarget = listening ? 4.0F * listeningAge * (1.0F - listeningAge) : 0.0F;
        nod_ += (nodTarget - nod_) * (1.0F - std::exp(-deltaTime * 16.0F));
        const float tilt = listening ? -1.9F : thinking ? 2.6F : 0.0F;
        poseTilt_ += (tilt - poseTilt_) * posture;
        const float weight = activeMotionGroup_ == "Dance" && !_motionManager->IsFinished() ? 0.0F : 1.0F;
        AddParameter(eyeBallXIndex_, glanceX_ * weight);
        AddParameter(eyeBallYIndex_, glanceY_ * weight);
        AddParameter(angleXIndex_, headDrift_ * 9.0F * weight);
        AddParameter(angleYIndex_, (glanceY_ * 3.0F - nod_ * 3.0F + speechEnergy_ * 1.2F) * weight);
        AddParameter(angleZIndex_, (poseTilt_ + headDrift_ * 4.0F) * weight);
        AddParameter(bodyAngleXIndex_, (headDrift_ * 3.0F + speechEnergy_ * 1.1F) * weight);
        AddParameter(bodyAngleZIndex_, (poseTilt_ * 0.25F + speechEnergy_ * 0.5F) * weight);
    }

    void ApplyBlink() {
        const float t = idleTime_ - nextBlink_;
        if (t < 0) return;
        const auto ease = [](float x) { return x * x * (3.0F - 2.0F * x); };
        float openness = 0.0F;
        if (t < 0.095F) openness = 1.0F - ease(t / 0.095F);
        else if (t >= 0.295F) {
            nextBlink_ = idleTime_ + 2.3F + 4.0F * MotionVariation();
            return;
        } else if (t >= 0.135F) openness = ease((t - 0.135F) / 0.16F);
        for (csmUint32 i = 0; i < eyeBlinkIds_.GetSize(); ++i) {
            _model->MultiplyParameterValue(eyeBlinkIds_[i], openness);
        }
    }

    void ApplyGaze(csmFloat32 deltaTime) {
        const float eyes = 1.0F - std::exp(-deltaTime * 13.0F);
        const float head = 1.0F - std::exp(-deltaTime * 5.0F);
        gazeX_ += (gazeTargetX_ - gazeX_) * eyes;
        gazeY_ += (gazeTargetY_ - gazeY_) * eyes;
        headX_ += (gazeX_ - headX_) * head;
        headY_ += (gazeY_ - headY_) * head;
        attention_ += ((tracking_ ? 1.0F : 0.0F) - attention_) * (tracking_ ? eyes : head);
        if (attention_ < 0.001F) return;
        if (eyeBallXIndex_ >= 0) _model->SetParameterValue(eyeBallXIndex_, gazeX_ * 0.75F, attention_);
        if (eyeBallYIndex_ >= 0) _model->SetParameterValue(eyeBallYIndex_, -gazeY_ * 0.65F, attention_);
        if (angleXIndex_ >= 0) _model->SetParameterValue(angleXIndex_, headX_ * 14.0F, attention_ * 0.70F);
        if (angleYIndex_ >= 0) _model->SetParameterValue(angleYIndex_, -headY_ * 10.0F, attention_ * 0.62F);
    }

    bool reducedMotion_ = false;
    bool tracking_ = false;
    int attentionPhase_ = 0;
    float attentionSince_ = 0.0F, nextGlance_ = 0.0F;
    float glanceTargetX_ = 0.0F, glanceTargetY_ = 0.0F;
    float glanceX_ = 0.0F, glanceY_ = 0.0F, headDrift_ = 0.0F, poseTilt_ = 0.0F;
    float nod_ = 0.0F;
    std::minstd_rand motionRandom_{std::random_device{}()};
    float attention_ = 0, expressionRemaining_ = 0;
    CubismMatrix44 projection_;
    float gazeX_ = 0.0F, gazeY_ = 0.0F;
    float headX_ = 0.0F, headY_ = 0.0F;
    float gazeTargetX_ = 0.0F, gazeTargetY_ = 0.0F;
    ModelSource source_;
    std::unique_ptr<CubismModelSettingJson> setting_;
    std::unordered_map<std::string, ACubismMotion*> motions_;
    std::unordered_map<std::string, ACubismMotion*> expressions_;
    int64_t textureBaseBytes_ = 0;
    std::vector<HitMesh> hitMeshes_;
    float artLeft_ = std::numeric_limits<float>::max(), artRight_ = -artLeft_;
    float artBottom_ = std::numeric_limits<float>::max(), artTop_ = -artBottom_;
    float headCenterX_ = std::numeric_limits<float>::quiet_NaN();
    csmVector<CubismIdHandle> eyeBlinkIds_;
    csmVector<CubismIdHandle> lipSyncIds_;
    std::vector<GLuint> textures_;
    std::vector<csmInt32> lipSyncIndices_;
    csmFloat32 mouth_ = 0.0F;
    float jaw_ = 0.0F, speechWeight_ = 0.0F, speechEnergy_ = 0.0F, lastMotionStart_ = 0.0F;
    ACubismMotion* activeExpression_ = nullptr;
    ACubismMotion* neutralExpression_ = nullptr;
    int activeMotionIndex_ = -1;
    std::string activeMotionGroup_;
    csmFloat32 idleTime_ = 0.0F;
    csmInt32 angleXIndex_ = -1;
    csmInt32 angleYIndex_ = -1;
    csmInt32 angleZIndex_ = -1;
    csmInt32 bodyAngleXIndex_ = -1;
    csmInt32 bodyAngleZIndex_ = -1;
    csmInt32 eyeBallXIndex_ = -1;
    csmInt32 eyeBallYIndex_ = -1;
    bool speaking_ = false;
    bool naturalBlink_ = false, motionOwnsBlink_ = false;
    float nextBlink_ = 4.2F;
    float headMotionScale_ = 1.0F;
};

class Session {
public:
    Session(AAssetManager* assets, std::string modelPath, std::string resourceRoot, uint32_t backgroundColor)
        : assets_(assets),
          source_(assets, std::move(modelPath), std::move(resourceRoot)),
          clearRed_(static_cast<float>((backgroundColor >> 16U) & 0xffU) / 255.0F),
          clearGreen_(static_cast<float>((backgroundColor >> 8U) & 0xffU) / 255.0F),
          clearBlue_(static_cast<float>(backgroundColor & 0xffU) / 255.0F) {}

    ~Session() {
        try {
            SurfaceDestroyed();
        } catch (...) {
        }
    }

    void SetBackgroundColor(uint32_t backgroundColor) {
        clearRed_ = static_cast<float>((backgroundColor >> 16U) & 0xffU) / 255.0F;
        clearGreen_ = static_cast<float>((backgroundColor >> 8U) & 0xffU) / 255.0F;
        clearBlue_ = static_cast<float>(backgroundColor & 0xffU) / 255.0F;
    }

    void Prepare() {
        EnsureFramework(assets_);
        if (!model_) model_ = std::make_unique<NativeModel>(source_);
    }

    void SurfaceCreated(JNIEnv* environment, jobject surface, csmUint32 width, csmUint32 height, jobject loader) {
        ready_ = false;
        frameCount_ = 0;
        ResetFrameIntervals();
        consecutiveGlErrors_ = 0;
        width_ = std::max<csmUint32>(1U, width);
        height_ = std::max<csmUint32>(1U, height);
        interop_.Initialize(environment, surface, width_, height_);
        interop_.MakeCurrent();
        const char* renderer = reinterpret_cast<const char*>(glGetString(GL_RENDERER));
        const char* vendor = reinterpret_cast<const char*>(glGetString(GL_VENDOR));
        const char* version = reinterpret_cast<const char*>(glGetString(GL_VERSION));
        if (IsSoftwareRenderer(renderer) || version == nullptr) {
            throw std::runtime_error("OpenGL ES hardware context is unavailable");
        }
        glRenderer_ = renderer;
        glVendor_ = vendor == nullptr ? "" : vendor;
        glVersion_ = version;
        EnableGlDebugMessages();
        if (!model_) throw std::runtime_error("Live2D model preparation is incomplete");
        graphicsActive_ = true; // Partial uploads also need cleanup in this context.
        model_->CreateGraphics(environment, loader, width_, height_);
        model_->Resize(width_, height_);
        InitializeGpuTimers();
        glClearColor(clearRed_, clearGreen_, clearBlue_, 1.0F);
        glClear(GL_COLOR_BUFFER_BIT);
        ready_ = true;
        lastFrame_ = std::chrono::steady_clock::now();
    }

    bool ReleaseGraphics() {
        if (!graphicsActive_) return false;
        ready_ = false;
        ReleaseGpuTimers();
        model_->ReleaseGraphics();
        graphicsActive_ = false;
        return true;
    }

    void ReleaseGlobalGraphics() {
        CubismOffscreenManager_OpenGLES2::ReleaseInstance();
        Csm::Rendering::CubismShader_OpenGLES2::GetInstance()
            ->ReleaseInvalidShaderProgram();
        Csm::Rendering::CubismRenderer::StaticRelease();
    }

    bool SurfaceDestroyed(bool releaseGlobalGraphics = false) {
        ready_ = false;
        bool released = false;
        if (interop_.ready()) {
            interop_.MakeCurrent();
            released = ReleaseGraphics();
            if (released && releaseGlobalGraphics) {
                ReleaseGlobalGraphics();
            }
            interop_.Destroy();
        } else {
            released = graphicsActive_;
            graphicsActive_ = false;
        }
        return released;
    }

    void SurfaceChanged(JNIEnv* env, csmUint32 width, csmUint32 height, jobject loader) {
        if (!interop_.ready()) throw std::runtime_error("Vulkan presentation surface is unavailable");
        const csmUint32 nextWidth = std::max<csmUint32>(1U, width);
        const csmUint32 nextHeight = std::max<csmUint32>(1U, height);
        if (ready_ && width_ == nextWidth && height_ == nextHeight) return;
        if (nextWidth != width_ || nextHeight != height_) {
            interop_.MakeCurrent();
            interop_.Resize(nextWidth, nextHeight);
        }
        width_ = nextWidth;
        height_ = nextHeight;
        interop_.MakeCurrent();
        if (model_ && !graphicsActive_) {
            graphicsActive_ = true;
            try {
                model_->CreateGraphics(env, loader, width_, height_);
                InitializeGpuTimers();
            } catch (...) {
                ReleaseGraphics();
                throw;
            }
        }
        if (model_) model_->Resize(width_, height_);
        ready_ = graphicsActive_;
        glClearColor(clearRed_, clearGreen_, clearBlue_, 1.0F);
        glClear(GL_COLOR_BUFFER_BIT);
    }

    enum class FrameResult : jint { Deferred = -1, Idle = 0, FirstPresented = 1 };

    FrameResult DrawFrame() {
        if (!active_ || !ready_ || !model_) return FrameResult::Idle;
        if (!interop_.BeginFrame()) return FrameResult::Deferred;
        while (glGetError() != GL_NO_ERROR) {}
        PollGpuTimers();
        BeginGpuTimer();
        GLenum frameError = GL_NO_ERROR;
        const char* errorStage = "none";
        const auto captureError = [&](const char* stage) {
            const GLenum error = glGetError();
            if (frameError == GL_NO_ERROR && error != GL_NO_ERROR) {
                frameError = error;
                errorStage = stage;
            }
        };
        const auto now = std::chrono::steady_clock::now();
        const float interval = std::chrono::duration<float>(now - lastFrame_).count();
        if (!reducedMotion_ && frameIntervalStarted_) {
            frameIntervalsMs_[frameIntervalCursor_] = interval * 1000.0F;
            frameIntervalCursor_ = (frameIntervalCursor_ + 1) % frameIntervalsMs_.size();
            frameIntervalCount_ = std::min(frameIntervalCount_ + 1, frameIntervalsMs_.size());
        }
        frameIntervalStarted_ = true;
        const float delta = std::clamp(interval, 1.0F / 240.0F, 0.1F);
        lastFrame_ = now;
        glDisable(GL_DEPTH_TEST);
        glDisable(GL_CULL_FACE);
        glEnable(GL_BLEND);
        glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
        glClearColor(clearRed_, clearGreen_, clearBlue_, 1.0F);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
        captureError("frame setup");
        model_->Update(delta);
        auto* offscreenManager = CubismOffscreenManager_OpenGLES2::GetInstance();
        offscreenManager->BeginFrameProcess();
        captureError("offscreen begin");
        model_->Draw();
        captureError("model draw");
        offscreenManager->EndFrameProcess();
        captureError("offscreen end");
        offscreenManager->ReleaseStaleRenderTextures();
        captureError("offscreen release");
        EndGpuTimer();
        const bool presented = interop_.EndFrame();
        if (frameError != GL_NO_ERROR) {
            ++consecutiveGlErrors_;
            if (consecutiveGlErrors_ < 3U) return FrameResult::Deferred;
            std::ostringstream message;
            message << "Cubism OpenGL ES frame failed at " << errorStage
                    << ": 0x" << std::hex << frameError;
            const std::string frameworkLog = LastFrameworkLog();
            if (!frameworkLog.empty()) message << "; " << frameworkLog;
            throw std::runtime_error(message.str());
        }
        consecutiveGlErrors_ = 0;
        if (!presented) return FrameResult::Deferred;
        ++frameCount_;
        return frameCount_ == 1U ? FrameResult::FirstPresented : FrameResult::Idle;
    }

    void SetRenderPolicy(bool active, bool reducedMotion) {
        if (active != active_ || reducedMotion != reducedMotion_) {
            lastFrame_ = std::chrono::steady_clock::now();
            ResetFrameIntervals();
        }
        active_ = active;
        reducedMotion_ = reducedMotion;
        if (model_) model_->SetReducedMotion(reducedMotion);
    }

    std::string HitTest(float x, float y) {
        return ready_ && active_ && frameCount_ > 0 ? model_->HitTest(x, y) : "";
    }

    void SetGaze(float x, float y, bool tracking) {
        if (model_) model_->SetGaze(x, y, tracking);
    }

    void SetAttention(int phase) {
        if (model_) model_->SetAttention(phase);
    }

    void SetMouth(float value) {
        if (model_) model_->SetMouth(value);
    }

    void SetSpeaking(bool value) {
        if (model_) model_->SetSpeaking(value);
    }

    void Motion(const std::string& group, csmInt32 index) {
        if (!model_ || !model_->StartMotion(group, index, kPriorityForce)) {
            throw std::invalid_argument("Live2D motion does not exist");
        }
    }

    void Expression(const std::string& name) {
        if (!model_ || !model_->SetExpression(name)) {
            throw std::invalid_argument("Live2D expression does not exist");
        }
    }

    void ResetExpression() {
        if (model_) model_->ResetExpression();
    }

    std::string Diagnostics() const {
        const uint32_t core = Live2D::Cubism::Core::csmGetVersion();
        const uint32_t major = (core & 0xff000000U) >> 24U;
        const uint32_t minor = (core & 0x00ff0000U) >> 16U;
        const uint32_t patch = core & 0x0000ffffU;
        const bool vulkan = interop_.usesVulkan();
        const char* backend = vulkan ? "Cubism OpenGL ES -> AHardwareBuffer -> Vulkan" : "Cubism OpenGL ES -> EGL window";
        std::ostringstream output;
        output << "{\"type\":\"ready\",\"modelVersion\":3,"
               << "\"frameworkVersion\":\"Cubism SDK for Native 5 R.5\","
               << "\"coreVersion\":{\"major\":" << major
               << ",\"minor\":" << minor << ",\"patch\":" << patch << "},"
               << "\"renderer\":{\"api\":\"" << (vulkan ? "OpenGL ES + Vulkan" : "OpenGL ES") << "\","
               << "\"backend\":\"" << backend << "\","
               << "\"renderer\":\"" << JsonEscape(glRenderer_.c_str()) << "\","
               << "\"vendor\":\"" << JsonEscape(glVendor_.c_str()) << "\","
               << "\"version\":\"" << JsonEscape(glVersion_.c_str()) << "\","
               << "\"gpuTiming\":" << GpuTimingDiagnostics() << ','
               << "\"platform\":{\"vulkanInterop\":" << interop_.Diagnostics() << "}},"
               << "\"rendererPolicy\":{\"actualBackend\":"
               << '"' << backend << "\","
               << "\"hardwareRequired\":true,\"presentationBackend\":\"" << (vulkan ? "Vulkan swapchain" : "EGL window") << "\"},"
               << "\"frameCount\":" << frameCount_ << ','
               << "\"frameIntervals\":" << FrameIntervalDiagnostics() << ','
               << "\"performance\":" << (model_ ? model_->PerformanceState() : "{}") << ','
               << "\"lipSyncIds\":" << (model_ ? model_->LipSyncJson() : "[]") << ','
               << "\"naturalCapabilities\":" << (model_ ? model_->NaturalCapabilities() : "{}") << '}';
        return output.str();
    }

private:
    void ResetFrameIntervals() {
        frameIntervalStarted_ = false;
        frameIntervalCount_ = frameIntervalCursor_ = 0;
    }

    std::string FrameIntervalDiagnostics() const {
        auto sample = frameIntervalsMs_;
        std::sort(sample.begin(), sample.begin() + frameIntervalCount_);
        std::ostringstream out;
        out << "{\"samples\":" << frameIntervalCount_;
        if (frameIntervalCount_ > 0) {
            out << ",\"p50Ms\":" << sample[(frameIntervalCount_ - 1) / 2]
                << ",\"p95Ms\":" << sample[(frameIntervalCount_ * 95 + 99) / 100 - 1]
                << ",\"maxMs\":" << sample[frameIntervalCount_ - 1];
        }
        out << '}';
        return out.str();
    }

    void InitializeGpuTimers() {
        ReleaseGpuTimers();
        const char* extensions = reinterpret_cast<const char*>(glGetString(GL_EXTENSIONS));
        if (extensions == nullptr || std::strstr(extensions, "GL_EXT_disjoint_timer_query") == nullptr) {
            return;
        }
        genQueries_ = reinterpret_cast<PFNGLGENQUERIESEXTPROC>(
            eglGetProcAddress("glGenQueriesEXT"));
        deleteQueries_ = reinterpret_cast<PFNGLDELETEQUERIESEXTPROC>(
            eglGetProcAddress("glDeleteQueriesEXT"));
        beginQuery_ = reinterpret_cast<PFNGLBEGINQUERYEXTPROC>(
            eglGetProcAddress("glBeginQueryEXT"));
        endQuery_ = reinterpret_cast<PFNGLENDQUERYEXTPROC>(
            eglGetProcAddress("glEndQueryEXT"));
        getQueryObjectUiv_ = reinterpret_cast<PFNGLGETQUERYOBJECTUIVEXTPROC>(
            eglGetProcAddress("glGetQueryObjectuivEXT"));
        getQueryObjectUi64v_ = reinterpret_cast<PFNGLGETQUERYOBJECTUI64VEXTPROC>(
            eglGetProcAddress("glGetQueryObjectui64vEXT"));
        if (genQueries_ == nullptr || deleteQueries_ == nullptr || beginQuery_ == nullptr ||
            endQuery_ == nullptr || getQueryObjectUiv_ == nullptr || getQueryObjectUi64v_ == nullptr) {
            return;
        }
        genQueries_(static_cast<GLsizei>(gpuQueries_.size()), gpuQueries_.data());
        gpuTimerSupported_ = std::all_of(
            gpuQueries_.begin(), gpuQueries_.end(), [](GLuint query) { return query != 0; });
        gpuWindowStarted_ = std::chrono::steady_clock::now();
        gpuWindowNanos_ = 0;
        gpuTimerPercent_ = 0.0;
        gpuTimerHasSample_ = false;
        gpuQueryPending_.fill(false);
    }

    void ReleaseGpuTimers() {
        if (gpuTimerActive_ && endQuery_ != nullptr) endQuery_(GL_TIME_ELAPSED_EXT);
        gpuTimerActive_ = false;
        if (deleteQueries_ != nullptr && std::any_of(
                gpuQueries_.begin(), gpuQueries_.end(), [](GLuint query) { return query != 0; })) {
            deleteQueries_(static_cast<GLsizei>(gpuQueries_.size()), gpuQueries_.data());
        }
        gpuQueries_.fill(0);
        gpuQueryPending_.fill(false);
        gpuTimerSupported_ = false;
    }

    void PollGpuTimers() {
        if (!gpuTimerSupported_) return;
        GLint disjoint = GL_FALSE;
        glGetIntegerv(GL_GPU_DISJOINT_EXT, &disjoint);
        if (disjoint == GL_TRUE) {
            gpuWindowNanos_ = 0;
            gpuWindowStarted_ = std::chrono::steady_clock::now();
        }
        for (size_t index = 0; index < gpuQueries_.size(); ++index) {
            if (!gpuQueryPending_[index]) continue;
            GLuint available = GL_FALSE;
            getQueryObjectUiv_(gpuQueries_[index], GL_QUERY_RESULT_AVAILABLE_EXT, &available);
            if (available != GL_TRUE) continue;
            GLuint64 elapsed = 0;
            getQueryObjectUi64v_(gpuQueries_[index], GL_QUERY_RESULT_EXT, &elapsed);
            gpuQueryPending_[index] = false;
            if (disjoint != GL_TRUE) gpuWindowNanos_ += elapsed;
        }
        const auto now = std::chrono::steady_clock::now();
        const auto wallNanos = std::chrono::duration_cast<std::chrono::nanoseconds>(
            now - gpuWindowStarted_).count();
        if (wallNanos >= 1'000'000'000LL) {
            gpuTimerPercent_ = std::clamp(
                static_cast<double>(gpuWindowNanos_) * 100.0 / static_cast<double>(wallNanos),
                0.0, 100.0);
            gpuTimerHasSample_ = disjoint != GL_TRUE;
            gpuWindowNanos_ = 0;
            gpuWindowStarted_ = now;
        }
    }

    void BeginGpuTimer() {
        if (!gpuTimerSupported_ || gpuTimerActive_) return;
        for (size_t offset = 0; offset < gpuQueries_.size(); ++offset) {
            const size_t index = (gpuQueryCursor_ + offset) % gpuQueries_.size();
            if (gpuQueryPending_[index]) continue;
            beginQuery_(GL_TIME_ELAPSED_EXT, gpuQueries_[index]);
            gpuTimerActive_ = true;
            gpuActiveQuery_ = index;
            gpuQueryCursor_ = (index + 1) % gpuQueries_.size();
            return;
        }
    }

    void EndGpuTimer() {
        if (!gpuTimerActive_) return;
        endQuery_(GL_TIME_ELAPSED_EXT);
        gpuQueryPending_[gpuActiveQuery_] = true;
        gpuTimerActive_ = false;
    }

    std::string GpuTimingDiagnostics() const {
        std::ostringstream output;
        output << "{\"available\":" << (gpuTimerHasSample_ ? "true" : "false")
               << ",\"scope\":\"Live2D renderer\","
               << "\"source\":\"GL_EXT_disjoint_timer_query\"";
        if (gpuTimerHasSample_) output << ",\"percent\":" << gpuTimerPercent_;
        output << '}';
        return output.str();
    }

    AAssetManager* assets_;
    ModelSource source_;
    std::unique_ptr<NativeModel> model_;
    csmUint32 width_ = 1;
    csmUint32 height_ = 1;
    bool ready_ = false;
    bool graphicsActive_ = false;
    uint64_t frameCount_ = 0;
    std::array<float, 240> frameIntervalsMs_{};
    size_t frameIntervalCount_ = 0, frameIntervalCursor_ = 0;
    bool frameIntervalStarted_ = false, reducedMotion_ = false;
    uint32_t consecutiveGlErrors_ = 0;
    std::array<GLuint, 4> gpuQueries_{};
    std::array<bool, 4> gpuQueryPending_{};
    size_t gpuQueryCursor_ = 0;
    size_t gpuActiveQuery_ = 0;
    bool gpuTimerSupported_ = false;
    bool gpuTimerActive_ = false;
    bool gpuTimerHasSample_ = false;
    uint64_t gpuWindowNanos_ = 0;
    double gpuTimerPercent_ = 0.0;
    std::chrono::steady_clock::time_point gpuWindowStarted_;
    PFNGLGENQUERIESEXTPROC genQueries_ = nullptr;
    PFNGLDELETEQUERIESEXTPROC deleteQueries_ = nullptr;
    PFNGLBEGINQUERYEXTPROC beginQuery_ = nullptr;
    PFNGLENDQUERYEXTPROC endQuery_ = nullptr;
    PFNGLGETQUERYOBJECTUIVEXTPROC getQueryObjectUiv_ = nullptr;
    PFNGLGETQUERYOBJECTUI64VEXTPROC getQueryObjectUi64v_ = nullptr;
    std::chrono::steady_clock::time_point lastFrame_;
    std::string glRenderer_;
    std::string glVendor_;
    std::string glVersion_;
    talk2u::VulkanInterop interop_;
    bool active_ = true;
    float clearRed_;
    float clearGreen_;
    float clearBlue_;
};

std::mutex sessionsMutex;
std::unordered_map<jlong, std::unique_ptr<Session>> sessions;
Session* graphicsOwner = nullptr;
jlong nextSession = 1;

Session& FindSession(jlong handle) {
    const auto item = sessions.find(handle);
    if (item == sessions.end()) throw std::invalid_argument("Live2D session is unavailable");
    return *item->second;
}

void ReleaseSessionGraphics(Session& session) {
    const bool ownsGlobalGraphics = graphicsOwner == &session;
    session.SurfaceDestroyed(ownsGlobalGraphics);
    if (ownsGlobalGraphics) graphicsOwner = nullptr;
}

template <typename Action>
void Invoke(JNIEnv* environment, Action action) {
    try {
        std::lock_guard<std::mutex> lock(sessionsMutex);
        action();
    } catch (const std::exception& error) {
        Throw(environment, error.what());
    }
}

}

extern "C" JNIEXPORT jint JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeLatestMocVersion(JNIEnv*, jobject) {
    return static_cast<jint>(Live2D::Cubism::Core::csmGetLatestMocVersion());
}

extern "C" JNIEXPORT jlong JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeCreate(
    JNIEnv* environment,
    jobject,
    jobject assetManager,
    jstring modelPath,
    jstring resourceRoot,
    jint backgroundColor) {
    try {
        AAssetManager* assets = AAssetManager_fromJava(environment, assetManager);
        auto session = std::make_unique<Session>(
            assets,
            JStringToUtf8(environment, modelPath),
            JStringToUtf8(environment, resourceRoot),
            static_cast<uint32_t>(backgroundColor));
        std::lock_guard<std::mutex> lock(sessionsMutex);
        const jlong handle = nextSession++;
        sessions.emplace(handle, std::move(session));
        return handle;
    } catch (const std::exception& error) {
        Throw(environment, error.what());
        return 0;
    }
}

extern "C" JNIEXPORT void JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeSetBackgroundColor(
    JNIEnv* environment,
    jobject,
    jlong handle,
    jint backgroundColor) {
    Invoke(environment, [&] {
        FindSession(handle).SetBackgroundColor(static_cast<uint32_t>(backgroundColor));
    });
}

extern "C" JNIEXPORT void JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativePrepare(
    JNIEnv* environment,
    jobject,
    jlong handle) {
    Invoke(environment, [&] { FindSession(handle).Prepare(); });
}

extern "C" JNIEXPORT void JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeSurfaceCreated(
    JNIEnv* environment,
    jobject,
    jlong handle,
    jobject surface,
    jint width,
    jint height,
    jobject loader) {
    try {
        std::lock_guard<std::mutex> lock(sessionsMutex);
        Session& session = FindSession(handle);
        if (graphicsOwner != nullptr && graphicsOwner != &session) {
            ReleaseSessionGraphics(*graphicsOwner);
        }
        ReleaseSessionGraphics(session);
        try {
            session.SurfaceCreated(
                environment,
                surface,
                static_cast<csmUint32>(std::max(1, width)),
                static_cast<csmUint32>(std::max(1, height)), loader);
            graphicsOwner = &session;
        } catch (...) {
            ReleaseSessionGraphics(session);
            throw;
        }
    } catch (const std::exception& error) {
        Throw(environment, error.what());
    }
}

extern "C" JNIEXPORT void JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeSurfaceDestroyed(
    JNIEnv* environment,
    jobject,
    jlong handle) {
    Invoke(environment, [&] { ReleaseSessionGraphics(FindSession(handle)); });
}

extern "C" JNIEXPORT void JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeSurfaceChanged(
    JNIEnv* environment,
    jobject,
    jlong handle,
    jint width,
    jint height,
    jobject loader) {
    Invoke(environment, [&] {
        FindSession(handle).SurfaceChanged(environment,
            static_cast<csmUint32>(std::max(1, width)),
            static_cast<csmUint32>(std::max(1, height)), loader);
    });
}

extern "C" JNIEXPORT jint JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeDrawFrame(
    JNIEnv* environment,
    jobject,
    jlong handle) {
    jint result = 0;
    Invoke(environment, [&] {
        result = static_cast<jint>(FindSession(handle).DrawFrame());
    });
    return result;
}

extern "C" JNIEXPORT void JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeSetRenderPolicy(
    JNIEnv* environment, jobject, jlong handle, jboolean active, jboolean reducedMotion) {
    Invoke(environment, [&] {
        FindSession(handle).SetRenderPolicy(active == JNI_TRUE, reducedMotion == JNI_TRUE);
    });
}

extern "C" JNIEXPORT void JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeSetGaze(
    JNIEnv* environment, jobject, jlong handle, jfloat x, jfloat y, jboolean tracking) {
    Invoke(environment, [&] { FindSession(handle).SetGaze(x, y, tracking == JNI_TRUE); });
}

extern "C" JNIEXPORT void JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeSetAttention(
    JNIEnv* environment, jobject, jlong handle, jint phase) {
    Invoke(environment, [&] { FindSession(handle).SetAttention(phase); });
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeHitTest(
    JNIEnv* environment, jobject, jlong handle, jfloat x, jfloat y) {
    jstring area = nullptr;
    Invoke(environment, [&] { area = Utf8ToJString(environment, FindSession(handle).HitTest(x, y)); });
    return area;
}

extern "C" JNIEXPORT void JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeSetMouth(
    JNIEnv* environment,
    jobject,
    jlong handle,
    jfloat value) {
    Invoke(environment, [&] { FindSession(handle).SetMouth(value); });
}

extern "C" JNIEXPORT void JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeSetSpeaking(
    JNIEnv* environment,
    jobject,
    jlong handle,
    jboolean value) {
    Invoke(environment, [&] { FindSession(handle).SetSpeaking(value == JNI_TRUE); });
}

extern "C" JNIEXPORT void JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeMotion(
    JNIEnv* environment,
    jobject,
    jlong handle,
    jstring group,
    jint index) {
    const std::string groupValue = JStringToUtf8(environment, group);
    Invoke(environment, [&] { FindSession(handle).Motion(groupValue, index); });
}

extern "C" JNIEXPORT void JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeExpression(
    JNIEnv* environment,
    jobject,
    jlong handle,
    jstring name) {
    const std::string nameValue = JStringToUtf8(environment, name);
    Invoke(environment, [&] { FindSession(handle).Expression(nameValue); });
}

extern "C" JNIEXPORT void JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeResetExpression(
    JNIEnv* environment,
    jobject,
    jlong handle) {
    Invoke(environment, [&] { FindSession(handle).ResetExpression(); });
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeDiagnostics(
    JNIEnv* environment,
    jobject,
    jlong handle) {
    try {
        std::lock_guard<std::mutex> lock(sessionsMutex);
        return Utf8ToJString(environment, FindSession(handle).Diagnostics());
    } catch (const std::exception& error) {
        Throw(environment, error.what());
        return nullptr;
    }
}

extern "C" JNIEXPORT void JNICALL
Java_com_blue_talk2u_Live2dNativeBridge_nativeDestroy(
    JNIEnv*,
    jobject,
    jlong handle) {
    std::lock_guard<std::mutex> lock(sessionsMutex);
    const auto item = sessions.find(handle);
    if (item == sessions.end()) return;
    ReleaseSessionGraphics(*item->second);
    sessions.erase(item);
}
