package com.johntsui.stroom

import java.io.InputStream
import java.io.OutputStream

/** Copies a SAF document without buffering the full backup in memory. */
object SafStreamCopy {
    const val BUFFER_SIZE = 64 * 1024

    fun copy(input: InputStream, output: OutputStream) {
        val buffer = ByteArray(BUFFER_SIZE)
        while (true) {
            val count = input.read(buffer)
            if (count == -1) return
            output.write(buffer, 0, count)
        }
    }
}
