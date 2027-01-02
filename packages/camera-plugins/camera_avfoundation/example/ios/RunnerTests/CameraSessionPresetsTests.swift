// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import AVFoundation
import XCTest

@testable import camera_avfoundation

// Import Objective-C part of the implementation when SwiftPM is used.
#if canImport(camera_avfoundation_objc)
  import camera_avfoundation_objc
#endif

/// Includes test cases related to resolution presets setting operations for FLTCam class.
final class CameraSessionPresetsTests: XCTestCase {
  private func photoFormat(_ width: Int32, _ height: Int32, stillWidth: Int32)
    -> MockCaptureDeviceFormat
  {
    let format = MockCaptureDeviceFormat(width: width, height: height)
    format.supportedMaxPhotoDimensions = [
      CMVideoDimensions(width: stillWidth, height: stillWidth / 4 * 3),
      CMVideoDimensions(width: 640, height: 480),
    ]
    format.flutterVideoSupportedFrameRateRanges = [
      MockFrameRateRange(minFrameRate: 5, maxFrameRate: 30)
    ]
    return format
  }

  @available(iOS 16.0, *)
  func testPhotoPreviewPrefersLargeStillOverSmallerBuffer() {
    let hd = photoFormat(1280, 720, stillWidth: 4032)
    let best = photoFormat(4032, 3024, stillWidth: 8064)
    let smaller = photoFormat(1280, 960, stillWidth: 4032)
    let selected = DefaultCamera.photoPreviewFormat(from: [hd, smaller, best], current: hd)
    XCTAssertTrue(selected === best)
  }

  @available(iOS 16.0, *)
  func testPhotoPreviewKeepsHDWhenOnlyVGAOrLowerQualityStillsAvailable() {
    let hd = photoFormat(1280, 720, stillWidth: 4032)
    let vga = photoFormat(640, 480, stillWidth: 4032)
    let smaller = photoFormat(1280, 960, stillWidth: 1920)
    XCTAssertNil(DefaultCamera.photoPreviewFormat(from: [hd, smaller, vga], current: hd))
  }

  func testResolutionPresetWithBestFormat_mustUpdateCaptureSessionPreset() {
    let expectedPreset = AVCaptureSession.Preset.inputPriority
    let presetExpectation = expectation(description: "Expected preset set")
    let lockForConfigurationExpectation = expectation(
      description: "Expected lockForConfiguration called")

    let videoSessionMock = MockCaptureSession()
    videoSessionMock.setSessionPresetStub = { preset in
      if preset == expectedPreset {
        presetExpectation.fulfill()
      }
    }
    let captureFormatMock = MockCaptureDeviceFormat()
    let captureDeviceMock = MockCaptureDevice()
    captureDeviceMock.flutterFormats = [captureFormatMock]
    captureDeviceMock.flutterActiveFormat = captureFormatMock
    captureDeviceMock.lockForConfigurationStub = {
      lockForConfigurationExpectation.fulfill()
    }

    let configuration = CameraTestUtils.createTestCameraConfiguration()
    configuration.videoCaptureDeviceFactory = { _ in captureDeviceMock }
    configuration.videoDimensionsConverter = { format in
      return CMVideoDimensions(width: 1, height: 1)
    }
    configuration.videoCaptureSession = videoSessionMock
    configuration.mediaSettings = CameraTestUtils.createDefaultMediaSettings(
      resolutionPreset: FCPPlatformResolutionPreset.max)

    let _ = CameraTestUtils.createTestCamera(configuration)

    waitForExpectations(timeout: 30, handler: nil)
  }

  func testResolutionPresetWithCanSetSessionPresetMax_mustUpdateCaptureSessionPreset() {
    let expectedPreset = AVCaptureSession.Preset.hd4K3840x2160
    let expectation = self.expectation(description: "Expected preset set")

    let videoSessionMock = MockCaptureSession()
    // Make sure that setting resolution preset for session always succeeds.
    videoSessionMock.canSetSessionPresetStub = { _ in true }
    videoSessionMock.setSessionPresetStub = { preset in
      if preset == expectedPreset {
        expectation.fulfill()
      }
    }

    let configuration = CameraTestUtils.createTestCameraConfiguration()
    configuration.videoCaptureSession = videoSessionMock
    configuration.mediaSettings = CameraTestUtils.createDefaultMediaSettings(
      resolutionPreset: FCPPlatformResolutionPreset.max)
    configuration.videoCaptureDeviceFactory = { _ in MockCaptureDevice() }

    let _ = CameraTestUtils.createTestCamera(configuration)

    waitForExpectations(timeout: 30, handler: nil)
  }

  func testResolutionPresetWithCanSetSessionPresetUltraHigh_mustUpdateCaptureSessionPreset() {
    let expectedPreset = AVCaptureSession.Preset.hd4K3840x2160
    let expectation = self.expectation(description: "Expected preset set")

    let videoSessionMock = MockCaptureSession()
    // Make sure that setting resolution preset for session always succeeds.
    videoSessionMock.canSetSessionPresetStub = { _ in true }
    // Expect that setting "ultraHigh" resolutionPreset correctly updates videoCaptureSession.
    videoSessionMock.setSessionPresetStub = { preset in
      if preset == expectedPreset {
        expectation.fulfill()
      }
    }

    let configuration = CameraTestUtils.createTestCameraConfiguration()
    configuration.videoCaptureSession = videoSessionMock
    configuration.mediaSettings = CameraTestUtils.createDefaultMediaSettings(
      resolutionPreset: FCPPlatformResolutionPreset.ultraHigh)

    let _ = CameraTestUtils.createTestCamera(configuration)

    waitForExpectations(timeout: 30, handler: nil)
  }
}
