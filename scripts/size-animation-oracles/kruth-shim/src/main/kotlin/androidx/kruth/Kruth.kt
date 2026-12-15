// remote-core's tests import androidx.kruth (AndroidX's Truth port); outside AndroidX, Truth stands
// in.
package androidx.kruth

import com.google.common.truth.BooleanSubject
import com.google.common.truth.FloatSubject
import com.google.common.truth.IntegerSubject
import com.google.common.truth.StringSubject
import com.google.common.truth.Subject
import com.google.common.truth.Truth

fun assertThat(actual: Any?): Subject = Truth.assertThat(actual)

fun assertThat(actual: Boolean?): BooleanSubject = Truth.assertThat(actual)

fun assertThat(actual: Float?): FloatSubject = Truth.assertThat(actual)

fun assertThat(actual: Int?): IntegerSubject = Truth.assertThat(actual)

fun assertThat(actual: String?): StringSubject = Truth.assertThat(actual)
