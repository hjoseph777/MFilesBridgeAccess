Option Explicit
Dim created
created = CDate(PropertyValues.SearchForProperty(21).TypedValue.DisplayValue)
If DateDiff("n", created, Now()) >= 1 Then 'change the 1 to the number of minutes to pause
AllowStateTransition = True
End If
