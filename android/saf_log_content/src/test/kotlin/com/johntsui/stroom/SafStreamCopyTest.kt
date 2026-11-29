package com.johntsui.stroom

import java.io.ByteArrayOutputStream
import java.io.InputStream
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SafStreamCopyTest {
    @Test
    fun copiesLargeInputInBoundedChunksWithoutChangingItsContents() {
        val source = ByteArray(200_000) { (it % 251).toByte() }
        var largestRequestedRead = 0
        val input =
            object : InputStream() {
                private var offset = 0

                override fun read(): Int =
                    if (offset == source.size) {
                        -1
                    } else {
                        source[offset++].toInt() and 0xff
                    }

                override fun read(buffer: ByteArray, start: Int, length: Int): Int {
                    largestRequestedRead = maxOf(largestRequestedRead, length)
                    if (offset == source.size) return -1
                    val count = minOf(length, source.size - offset)
                    source.copyInto(buffer, start, offset, offset + count)
                    offset += count
                    return count
                }
            }
        val output = ByteArrayOutputStream()

        SafStreamCopy.copy(input, output)

        assertTrue("read buffer must be bounded to 64 KB", largestRequestedRead <= SafStreamCopy.BUFFER_SIZE)
        assertArrayEquals(source, output.toByteArray())
    }
}
