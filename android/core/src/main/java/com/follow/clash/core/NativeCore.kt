package com.follow.clash.core

import com.follow.clash.core.mobile.Mobile

interface FrameReceiver {
    fun onFrame(frame: ByteArray): Boolean

    fun onClosed()
}

interface PlatformHost {
    fun protect(fd: Int): Boolean

    fun resolveUid(
        protocol: Int,
        source: String,
        target: String,
    ): Int

    fun resolvePackage(uid: Int): String
}

interface FrameTransport {
    fun open(receiver: FrameReceiver): Long

    fun send(
        session: Long,
        frame: ByteArray,
    ): Boolean

    fun close(session: Long)
}

/** Reaches the host of this process, or opens it with what [given] says in JSON. */
class HostTransport(private val given: () -> String) : FrameTransport {
    override fun open(receiver: FrameReceiver): Long {
        NativeCore.load()
        System.loadLibrary("bridge")
        return Mobile.openHost(given(), receiver)
    }

    override fun send(
        session: Long,
        frame: ByteArray,
    ): Boolean = Mobile.sendToHost(session, frame)

    override fun close(session: Long) = Mobile.closeHost(session)
}

object NativeCore : FrameTransport {
    // Dart's DynamicLibrary.open finds the loaded library; JNI_OnLoad is what starts the Core.
    fun load() = Mobile.touch()

    override fun open(receiver: FrameReceiver): Long = Mobile.openSession(receiver)

    override fun send(
        session: Long,
        frame: ByteArray,
    ): Boolean = Mobile.sendFrame(session, frame)

    override fun close(session: Long) = Mobile.closeSession(session)

    fun setPlatformHost(host: PlatformHost?) = Mobile.setPlatformHost(host)

    fun adoptFd(fd: Int): Long = Mobile.adoptFd(fd)
}
